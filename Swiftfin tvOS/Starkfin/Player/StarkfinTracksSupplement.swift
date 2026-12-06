//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

/// Panel tab: audio and subtitle track pickers as two rows of chips. Selection goes through
/// upstream's `MediaPlayerItem` track API, which also handles reloads and track preferences.
struct StarkfinTracksSupplement: VideoPlayerSupplement {

    let id = "starkfin.panel.tracks"

    var displayTitle: String {
        PlayerPanelTab.audioAndSubtitles.title
    }

    var body: some View {
        StarkfinTracksPanel()
    }
}

private struct StarkfinTracksPanel: View {

    @Environment(MediaSession.self)
    private var mediaSession

    var body: some View {
        if let playbackItem = mediaSession.playbackItem {
            VStack(alignment: .leading, spacing: 36) {
                if playbackItem.audioStreams.isNotEmpty {
                    StarkfinTrackRow(
                        title: L10n.audio,
                        options: TrackOptions.audio(
                            TrackLabels.audio(playbackItem.audioStreams.compactMap(TrackStream.init(stream:))),
                            selectedIndex: playbackItem.selectedAudioStreamIndex
                        )
                    ) { index in
                        playbackItem.selectedAudioStreamIndex = index
                    }
                }

                if playbackItem.subtitleStreams.isNotEmpty {
                    StarkfinTrackRow(
                        title: L10n.subtitles,
                        options: TrackOptions.subtitles(
                            TrackLabels.subtitles(playbackItem.subtitleStreams.compactMap(TrackStream.init(stream:))),
                            selectedIndex: playbackItem.subtitleTrackIndex(secondary: false),
                            isEnabled: playbackItem.subtitlesEnabled
                        )
                    ) { index in
                        if index == TrackOptions.offIndex {
                            playbackItem.setSubtitlesEnabled(false)
                        } else {
                            playbackItem.setSubtitleTrack(index: index, secondary: false)
                            playbackItem.setSubtitlesEnabled(true)
                        }
                    }
                }
            }
            .disabled(!playbackItem.canSelectTracks)
            .starkfinPanelContent()
        }
    }
}

private struct StarkfinTrackRow: View {

    let title: String
    let options: [TrackOption]
    let select: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.dimText)

            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    ForEach(options) { option in
                        Button {
                            select(option.index)
                        } label: {
                            Label(option.title, systemImage: "checkmark")
                                .labelStyle(StarkfinTrackChipLabelStyle(isSelected: option.isSelected))
                        }
                        .buttonStyle(StarkfinChipButtonStyle(isSelected: option.isSelected))
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .focusSection()
        }
    }
}

/// A checkmark before the selected track's name.
private struct StarkfinTrackChipLabelStyle: LabelStyle {

    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            if isSelected {
                configuration.icon
            }
            configuration.title
        }
    }
}
