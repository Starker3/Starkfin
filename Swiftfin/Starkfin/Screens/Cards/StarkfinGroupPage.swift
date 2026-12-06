//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Views/ContentGroupView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import SwiftUI

/// A Starkfin page of content groups on iOS (Home and For You): upstream's `ContentGroupView`, drawn with
/// `StarkfinGroupStack` on the Starkfin background (plan ruling R1). Its refreshes are upstream's, with the Apple TV's
/// refresh rules (Task 1): pull to refresh, after more than a minute on another tab or page, and after more than a
/// minute out of the app (NER-885 on the Apple TV, NER-1004 here).
struct StarkfinGroupPage<Provider: ContentGroupProvider>: View {

    @State
    private var options: ContentGroupParentOption = []
    @State
    private var isScrolled = false
    /// When the app last went to the background, for the refresh on its return (NER-1004).
    @State
    private var backgroundedAt: Date?

    @StateObject
    private var viewModel: ContentGroupViewModel<Provider>

    @TabItemSelected
    private var tabItemSelected

    /// Home (owner 18 Nov): no title in the bar, and no bar over the hero at the top, so nothing but the status bar
    /// and the profile button sits on the picture. Scrolled, the bar is solid as on other pages, still with no title.
    private let hidesTitle: Bool

    init(provider: Provider, hidesTitle: Bool = false) {
        _viewModel = StateObject(wrappedValue: ContentGroupViewModel(provider: provider))
        self.hidesTitle = hidesTitle
    }

    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id("top")

                    StarkfinGroupStack(
                        groups: viewModel.starkfinCandidateGroups,
                        resolvedIDs: Set(viewModel.groups.map(\.id))
                    )
                    .padding(.top, options.contains(.ignoreSafeAreaTop) ? 0 : 8)
                    .padding(.bottom, 24)
                    // The Home hero runs under the status bar, as upstream's groups ask (`.ignoreSafeAreaTop`).
                    .onPreferenceChange(ContentGroupCustomizationKey.self) { value in
                        options = value
                    }
                }
            }
            .ignoresSafeArea(edges: options.contains(.ignoreSafeAreaTop) ? .top : [])
            .scrollIndicators(.hidden)
            // Content scrolling under the title gets a solid bar in the page's top colour; at the top the hero runs
            // under a clear bar.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 12
            } action: { _, scrolled in
                isScrolled = scrolled
            }
            .toolbarBackground(StarkfinTheme.backgroundTop, for: .navigationBar)
            .toolbarBackground(isScrolled ? .visible : .hidden, for: .navigationBar)
            .modifier(StarkfinScrollEdgeEffect(isHidden: hidesTitle))
            .refreshable {
                await viewModel.background.refresh()
            }
            .onReceive(tabItemSelected) { event in
                if event.isRepeat, event.isRoot {
                    withAnimation {
                        proxy.scrollTo("top", anchor: .top)
                    }
                }
            }
        }
    }

    /// Something to show: a resolved group, or a row whose fetch failed, which shows Retry (part 2 spec §4). Only a
    /// page with neither says "No results". `fullRefresh` refreshes the rows' view models before it assigns `groups`,
    /// so a failed row's state is already set when this page redraws.
    private var hasRows: Bool {
        viewModel.groups.isNotEmpty || viewModel.starkfinCandidateGroups.contains { group in
            (group as? any StarkfinRowRepresentable)?.starkfinRowFailed == true
        }
    }

    private var nothingYet: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(L10n.noResults.localizedCapitalized, systemImage: "rectangle.on.rectangle.slash")

            Button("Try again") {
                viewModel.refresh()
            }
            .buttonStyle(StarkfinChipButtonStyle())
        }
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
            case .content:
                if hasRows {
                    content
                } else {
                    nothingYet
                }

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
        .navigationTitle(viewModel.provider.displayTitle)
        .toolbarTitleDisplayMode(.inline)
        // The title still names the page for the back button's menu; it's only taken off the bar.
        .toolbar(removing: hidesTitle ? .title : nil)
        .onFirstAppear {
            viewModel.refresh()
        }
        .sinceLastDisappear { interval in
            viewModel.refreshIfNeeded(sinceLastDisappear: interval)
        }
        // Server change messages sent while the app was in the background are lost, so after more than a minute
        // away, refresh as coming back from another tab does (NER-1004, as NER-885 on the Apple TV). A longer
        // absence that brings back Who's Watching replaces this page anyway.
        .onSceneDidEnterBackground {
            backgroundedAt = .now
        }
        .onSceneWillEnterForeground {
            if let backgroundedAt {
                self.backgroundedAt = nil
                viewModel.refreshIfNeeded(sinceLastDisappear: Date.now.timeIntervalSince(backgroundedAt))
            } else {
                viewModel.refreshIfPendingChanges()
            }
        }
    }
}

/// iOS 26 blurs and greys content scrolling under the bar (the scroll edge effect), which over the hero showed as a
/// light grey band behind the title (owner 18 Nov). Home and the detail page hide it: at the top nothing sits over the
/// picture, and scrolled the bar is solid.
struct StarkfinScrollEdgeEffect: ViewModifier {

    let isHidden: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(isHidden, for: .top)
        } else {
            content
        }
    }
}
