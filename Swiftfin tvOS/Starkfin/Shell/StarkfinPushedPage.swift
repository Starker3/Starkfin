//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

extension View {

    /// A page pushed inside a sidebar tab (detail pages, seasons, people, request detail).
    ///
    /// Upstream presents these full screen on tvOS, over the `TabView`, so the sidebar couldn't
    /// open from them. Pushed onto the tab's own `NavigationStack` instead, Left from the leftmost
    /// control opens the sidebar as it does on the tab's root page.
    func starkfinPushedPage() -> some View {
        modifier(StarkfinPushedPageModifier())
    }

    /// An invisible focus target for a pushed page's states that have nothing else to focus
    /// (loading, or a request that only shows its status). A pushed page needs focus: without it,
    /// Menu goes past the navigation stack and leaves the app, and Left can't open the sidebar.
    ///
    /// Switched off, it adds nothing: `focusable(false)` on a container also stops the buttons inside it
    /// taking focus (a requestable page's Request button), which left that page with nothing focused.
    @ViewBuilder
    func starkfinPushedPageFocusHolder(_ isEnabled: Bool = true) -> some View {
        if isEnabled {
            focusable()
                .focusEffectDisabled()
        } else {
            self
        }
    }
}

private struct StarkfinPushedPageModifier: ViewModifier {

    func body(content: Content) -> some View {
        // Laid out as they were when presented full screen, on the Starkfin background.
        content
            .environment(\.tabSafeAreaInsets, .zero)
            .background {
                ZStack {
                    StarkfinTheme.backgroundGradient
                    SidebarPillHider()
                }
                .ignoresSafeArea()
            }
    }
}

/// Keeps the collapsed sidebar pill ("‹ ⌂ Home") hidden on pushed pages, so the sidebar shows only
/// once Left opens it.
///
/// tvOS has no public API for this: the pill hides once the page's largest vertical scroll view
/// scrolls down. This empty, inert scroll view is larger than the page's own and starts scrolled to
/// its bottom. If a later tvOS changes that rule, the pill simply shows again.
private struct SidebarPillHider: View {

    var body: some View {
        ScrollView(.vertical) {
            Color.clear
                .containerRelativeFrame(.vertical) { length, _ in
                    length * 2
                }
        }
        .defaultScrollAnchor(.bottom)
        .scrollDisabled(true)
        .scrollIndicators(.hidden)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // A little larger than the screen, so it outsizes a full-screen page scroll view.
        .padding(-2)
    }
}
