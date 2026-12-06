//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinItemDetailView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

/// The Starkfin detail page on iOS (part 2 spec §3) for movies, shows and episodes: the hero with the actions, then
/// Episodes, Cast & Crew, Extras (when there are any) and More Like This, drawn with `StarkfinGroupStack`.
///
/// The hero runs under the status bar. At the top only the back button sits on the picture: no title, no bar and no
/// iOS 26 scroll edge effect (the grey band over the Home hero, owner 18 Nov). Scrolled, the bar is solid.
struct StarkfinItemDetailView: View {

    /// The hero group's id, which is also its id in the page's scroll view, so picking an episode can scroll up to
    /// it (NER-1063).
    static let heroScrollID = "starkfin-detail-hero"

    /// Owns the provider and its `base`; the page observes only this view model.
    @StateObject
    private var viewModel: ContentGroupViewModel<StarkfinItemDetailProvider>

    @State
    private var isScrolled = false
    /// Seerr's view of a series: "Request more seasons" and the missing seasons share it (part 3 plan ruling P3).
    @State
    private var seriesSeerr = StarkfinSeriesSeerr()
    /// When the app last went to the background with this page open (NER-1039).
    @State
    private var backgroundedAt: Date?
    /// Whether the page is on screen, not under another page or behind another tab.
    @State
    private var isShown = false
    /// A rebuild owed since the app came back while the page wasn't shown (NER-1039).
    @State
    private var rebuildsOnAppear = false

    init(provider: StarkfinItemDetailProvider) {
        self._viewModel = StateObject(wrappedValue: ContentGroupViewModel(provider: provider))
    }

    private var content: some View {
        ScrollViewReader { proxy in
            StarkfinEpisodePickScope(base: viewModel.provider.base) {
                withAnimation {
                    proxy.scrollTo(Self.heroScrollID, anchor: .top)
                }
            } content: {
                scrollContent
            }
        }
    }

    private var scrollContent: some View {
        ScrollView {
            StarkfinGroupStack(
                groups: viewModel.starkfinCandidateGroups,
                resolvedIDs: Set(viewModel.groups.map(\.id))
            )
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        // As `StarkfinGroupPage`: content scrolling under the bar gets a solid bar in the page's top colour; at the
        // top the picture runs under a clear one.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 12
        } action: { _, scrolled in
            isScrolled = scrolled
        }
        .toolbarBackground(StarkfinTheme.backgroundTop, for: .navigationBar)
        .toolbarBackground(isScrolled ? .visible : .hidden, for: .navigationBar)
        .modifier(StarkfinScrollEdgeEffect(isHidden: true))
        // A rebuild, so the play target and the item's own resume point are asked for again: a plain background
        // refresh only reloads the rows, and a movie's page has none that holds the movie (NER-1039).
        .refreshable {
            await viewModel.starkfinRebuild()
        }
    }

    /// Back from the background, the page rebuilds: the socket's changes sent meanwhile (a TV playing on through a
    /// show) never arrived, so the play target was the one from before (NER-1039, `DetailComebackRules`).
    private func cameBack() {
        let awaySeconds = backgroundedAt.map { Date.now.timeIntervalSince($0) }
        backgroundedAt = nil

        switch DetailComebackRules.refresh(awaySeconds: awaySeconds, hasContent: viewModel.state == .content, isShown: isShown) {
        case .none:
            break

        case .rebuildNow:
            Task {
                await viewModel.starkfinRebuild()
            }

        case .rebuildOnAppear:
            rebuildsOnAppear = true
        }
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
            case .content:
                content

            case .error:
                StarkfinInlineError(message: viewModel.error?.localizedDescription ?? L10n.unknownError) {
                    viewModel.refresh()
                }

            case .initial, .refreshing:
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
        .animation(.linear(duration: 0.2), value: viewModel.state)
        .environment(\.starkfinSeriesSeerr, seriesSeerr)
        .onFirstAppear {
            viewModel.refresh()
        }
        .sinceLastDisappear { interval in
            viewModel.refreshIfNeeded(sinceLastDisappear: interval)
        }
        .onAppear {
            isShown = true

            if rebuildsOnAppear {
                rebuildsOnAppear = false
                Task {
                    await viewModel.starkfinRebuild()
                }
            }
        }
        .onDisappear {
            isShown = false
        }
        .onSceneDidEnterBackground {
            backgroundedAt = .now
        }
        .onSceneWillEnterForeground {
            cameBack()
        }
        .background {
            StarkfinDetailBaseObserver(base: viewModel.provider.base)
        }
        // The title names the page for VoiceOver and the previous page's back menu; the hero shows the logo, so the
        // bar shows no title (as Home, `StarkfinGroupPage`).
        .navigationTitle(viewModel.provider.displayTitle)
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        // iOS 26's back button is clear glass, which took on the picture's colours (owner 18 Nov): this page draws
        // its own on a dark circle, as Home's profile button. Swiping back still works (checked on the simulator).
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                StarkfinBackButton()
            }
            .starkfinOwnBackground()

            // Opposite Back (part 4 C4).
            ToolbarItem(placement: .topBarTrailing) {
                StarkfinTVButton()
            }
            .starkfinOwnBackground()
        }
    }
}

/// The detail page's back button: the system chevron on its own dark circle, as Home's profile button
/// (`StarkfinSettingsBarButton`). The request page uses it too (part 3).
struct StarkfinBackButton: View {

    @Router
    private var router

    var body: some View {
        Button {
            router.dismiss()
        } label: {
            Image(systemName: "chevron.backward")
                .font(.body.weight(.semibold))
                .foregroundStyle(StarkfinTheme.text)
                .frame(width: 44, height: 44)
                .background {
                    Circle()
                        .fill(StarkfinTheme.backgroundBottom.opacity(0.8))
                        .overlay {
                            Circle()
                                .strokeBorder(StarkfinTheme.border, lineWidth: 1)
                        }
                }
                .contentShape(Circle())
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .accessibilityLabel("Back")
    }
}

/// Watches `base` for the page: shows action errors, and leaves the page if the item goes away. In its own small view
/// so changes to `base` don't re-evaluate the page.
private struct StarkfinDetailBaseObserver: View {

    @Router
    private var router

    @ObservedObject
    var base: ItemContentGroupProvider

    var body: some View {
        Color.clear
            .onChange(of: base.$item.value == nil) { _, isUnavailable in
                if isUnavailable {
                    router.dismiss()
                }
            }
            .errorMessage($base.actionError)
    }
}

/// Gives the page's episode rows the picked episode and the way to pick one (NER-1063). In its own small view so the
/// page itself isn't re-evaluated when `base` changes.
private struct StarkfinEpisodePickScope<Content: View>: View {

    @ObservedObject
    var base: ItemContentGroupProvider

    /// Called once the episode is picked: the page scrolls up to the hero.
    let didSelect: () -> Void
    @ViewBuilder
    let content: Content

    var body: some View {
        content
            .environment(\.starkfinSelectedEpisodeID, base.selectedEpisode?.id)
            .environment(\.starkfinSelectEpisode) { episode in
                Task {
                    await base.starkfinSelect(episode: episode)
                    didSelect()
                }
            }
    }
}

extension EnvironmentValues {

    /// Picks an episode on the open show page: it becomes the page's selected episode, so Play and the hero follow it
    /// (NER-1063). `nil` outside a detail page.
    @Entry
    var starkfinSelectEpisode: ((BaseItemDto) -> Void)? = nil

    /// The episode picked on the open page, so its row is highlighted. `nil` when none is.
    @Entry
    var starkfinSelectedEpisodeID: String? = nil
}
