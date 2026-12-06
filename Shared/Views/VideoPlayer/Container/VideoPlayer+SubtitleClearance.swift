//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import StarkfinKit
import SwiftUI

// Starkfin: subtitles move up above the player's controls while they show, and back down when they hide (NER-1084).
//
// The text subtitles (MPV's, drawn by `TextSubtitleOverlay`) were part of the video view, so they rested at the
// bottom of the screen under everything the player draws over the video: behind the progress bar on iPad, under
// the dimming and the dark fade on iPhone, under the title line and progress bar on the Apple TV, and nothing moved
// them while the controls showed. Now they are drawn in their own layer above the dimming, and that layer keeps them
// clear of the top of the controls. The controls live in another hosting view, so they report where they start
// (`ViewState.controlsTops`, global coordinates) and this layer measures itself in the same space.

extension VideoPlayer.ViewState {

    /// Where the bottom controls start, in global coordinates. `nil` until the view has been laid out.
    struct ControlsTops: Equatable {

        /// The progress bar (iOS: the slider and its time labels).
        var progress: CGFloat?
        /// Apple TV only: the title line and buttons above the progress bar.
        var controls: CGFloat?
    }

    /// The top of whatever bottom controls show right now, or `nil` when none do.
    var subtitleObstructionTop: CGFloat? {
        #if os(tvOS)
        // `PlayerChrome` reads only the presentation and scrubbing, not the playback position (A10X).
        let chrome = PlayerChrome.visibility(for: self)

        if chrome.showsControls {
            return controlsTops.controls ?? controlsTops.progress
        }

        return chrome.showsProgress ? controlsTops.progress : nil
        #else
        return isPresentingProgress ? controlsTops.progress : nil
        #endif
    }
}

extension VideoPlayer {

    /// Draws the player's own subtitles above the dimming, kept clear of the controls.
    struct SubtitleClearanceLayer: View {

        /// Between the bottom of the subtitles and the top of the controls.
        private static var gap: CGFloat {
            #if os(tvOS)
            30
            #else
            12
            #endif
        }

        @Environment(ViewState.self)
        private var viewState

        /// This layer's bottom edge in global coordinates.
        @State
        private var areaMaxY: CGFloat?

        let videoLayout: VideoLayout
        let subtitles: (VideoLayout, CGFloat) -> AnyView

        private var bottomClearance: CGFloat {
            guard let areaMaxY else { return 0 }

            return CGFloat(SubtitleClearance.bottomClearance(
                areaMaxY: Double(areaMaxY),
                controlsTopY: viewState.subtitleObstructionTop.map(Double.init),
                gap: Double(Self.gap)
            ))
        }

        var body: some View {
            let bottomClearance = bottomClearance

            ZStack {
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).maxY
                    } action: { maxY in
                        areaMaxY = maxY
                    }

                subtitles(videoLayout, bottomClearance)
                    // A panel or menu sheet is drawn over the video without a backdrop of its own; subtitles stay
                    // as faint behind it as they were under the dimming.
                        .opacity(viewState.isPresentingSupplement ? SubtitleClearance.underPanelOpacity : 1)
            }
            .animation(.easeInOut(duration: 0.25), value: bottomClearance)
            .animation(.linear(duration: 0.25), value: viewState.isPresentingSupplement)
            .allowsHitTesting(false)
        }
    }
}
