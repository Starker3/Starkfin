//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// ElegantFin's OSD gradient (spec 4): black 80% at the bottom, fading to transparent 45% of the way
/// up. The overlay keeps everything at the bottom, so there is no top gradient. No blur (A10X).
///
/// Upstream's player puts this above the video, inside its own view, so showing or hiding the
/// overlay only redraws this gradient, never the video view.
struct StarkfinOSDGradients: View {

    static let opacity: Double = 0.8
    /// High enough to sit behind the swipe-down panel's tab row as well as the overlay.
    static let fadeEnd: Double = 0.45

    @Environment(VideoPlayer.ViewState.self)
    private var viewState

    var body: some View {
        let chrome = PlayerChrome.visibility(for: viewState)

        ZStack {
            // Expanded supplements (Info, Live TV guide) draw no backdrop of their own.
            Color.black
                .opacity(0.8)
                .opacity(viewState.isPresentingFullScreenSupplement ? 1 : 0)

            bottomGradient
                .opacity(chrome.showsBottomGradient ? 1 : 0)
        }
        .animation(.linear(duration: 0.25), value: chrome)
        .animation(.linear(duration: 0.25), value: viewState.isPresentingFullScreenSupplement)
        .allowsHitTesting(false)
    }

    /// Eased rather than linear (walkthrough fix): the band under the title line, buttons and
    /// progress bar stays near 80% before fading out, so the controls read over bright scenes.
    private var bottomGradient: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(Self.opacity), location: 0),
                .init(color: .black.opacity(Self.opacity * 0.9), location: Self.fadeEnd * 0.45),
                .init(color: .black.opacity(Self.opacity * 0.5), location: Self.fadeEnd * 0.72),
                .init(color: .clear, location: Self.fadeEnd),
            ],
            startPoint: .bottom,
            endPoint: .top
        )
    }
}
