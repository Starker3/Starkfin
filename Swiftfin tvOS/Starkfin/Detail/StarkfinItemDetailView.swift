//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// Starkfin item detail page (spec 5.4) for movies, series and episodes: a full-bleed hero with
/// actions, then Episodes, Cast & Crew, Extras and More Like This. Gradients only, no blur (A10X).
struct StarkfinItemDetailView: View {

    enum Focus {
        static let play = "starkfin-detail-play"
    }

    @StateObject
    private var focusCoordinator = FocusCoordinator(initial: Focus.play)
    /// Owns the provider (`viewModel.provider`, a strong reference) and so its `base`. The page
    /// observes only this view model: season focus and base changes re-render just the views
    /// that read them (hero, actions, episodes), not the whole page.
    @StateObject
    private var viewModel: ContentGroupViewModel<StarkfinItemDetailProvider>
    /// Seerr's view of a series: "Request more seasons" and the season picker's missing seasons share one fetch
    /// (NER-986). The page body reads none of it, so it doesn't re-render when it changes.
    @State
    private var seriesSeerr = StarkfinSeriesSeerr()
    /// When the app last went to the background with this page open (NER-1042).
    @State
    private var backgroundedAt: Date?
    /// Whether the page is on screen, not under another page, the player or another tab.
    @State
    private var isShown = false
    /// A rebuild owed since the app came back while the page wasn't shown (NER-1042).
    @State
    private var rebuildsOnAppear = false

    init(provider: StarkfinItemDetailProvider) {
        self._viewModel = StateObject(wrappedValue: ContentGroupViewModel(provider: provider))
    }

    private var content: some View {
        ScrollView {
            ContentGroupVStack(groups: viewModel.groups)
                .padding(.bottom, EdgeInsets.edgePadding)
        }
        .ignoresSafeArea(.container, edges: [.horizontal, .top])
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
            case .content:
                content
            case .error:
                // Spec 6: inline message with Try again (ErrorView reads `.refreshable`).
                viewModel.error.map(ErrorView.init)
            case .initial, .refreshing:
                ProgressView()
                    .starkfinPushedPageFocusHolder()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
        .animation(.linear(duration: 0.2), value: viewModel.state)
        .refreshable {
            viewModel.refresh()
        }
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
        .toolbarVisibility(.hidden, for: .navigationBar)
        .environment(\.starkfinSeriesSeerr, seriesSeerr)
        .environmentObject(focusCoordinator)
    }

    /// Back from the background, the page rebuilds: the socket's changes sent meanwhile (the show watched on another
    /// device) never arrived, so Play would start the episode from before (NER-1042, as NER-1039 on iOS;
    /// `DetailComebackRules`).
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
}

/// Watches `base` for the page: shows action errors and leaves the page if the item goes away.
/// Kept in its own small view so base changes don't re-evaluate the page body.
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
