//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import MPVUI
import SwiftUI

struct MPVVideoPlayerView: View {

    @Environment(\.scenePhase)
    private var scenePhase

    let player: MPVPlayer
    let textSubtitles: TextSubtitlePresentation
    let layout: VideoPlayer.VideoLayout
    let isPictureInPictureActive: Bool

    private var videoSurface: MPVVideoPlayer {
        var surface = MPVVideoPlayer(player: player)

        if isPictureInPictureActive {
            surface = surface.videoOverlay {
                PictureInPictureSubtitleOverlay(presentation: textSubtitles)
            }
        }

        return surface
    }

    private var captionsAreVisible: Bool {
        if isPictureInPictureActive {
            return player.pictureInPicture.isVideoOverlayActive && !player.pictureInPicture.isSuspended
        }

        return scenePhase == .active
    }

    var body: some View {
        videoSurface
            .frame(width: layout.renderSize.width, height: layout.renderSize.height)
            .scaleEffect(layout.renderScale)
            .offset(layout.renderOffset)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            // Starkfin: the inline subtitles are drawn by `MPVSubtitleOverlayView`, above the dimming (NER-1084).
            .modifier(
                TextSubtitleReporting(
                    snapshot: textSubtitles.snapshot,
                    isVisible: captionsAreVisible
                )
            )
    }
}

/// Starkfin: the inline text subtitles, drawn above the player's dimming and kept `bottomClearance` points clear of
/// the bottom edge while the controls show (NER-1084). In Picture in Picture the video surface draws them instead.
struct MPVSubtitleOverlayView: View {

    let textSubtitles: TextSubtitlePresentation
    let layout: VideoPlayer.VideoLayout
    let bottomClearance: CGFloat
    let isPictureInPictureActive: Bool

    var body: some View {
        if !isPictureInPictureActive, let snapshot = textSubtitles.snapshot {
            TextSubtitleOverlay(snapshot: snapshot, videoLayout: layout, bottomClearance: bottomClearance, reportCaptions: nil)
        }
    }
}
