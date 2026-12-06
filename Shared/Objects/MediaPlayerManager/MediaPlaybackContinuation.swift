//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import StarkfinKit

/// Starkfin (Apple TV and iOS): a series' remembered track choices, matched into the episode about to play (track
/// selection spec, rule 4). Upstream snapshotted the previous episode's tracks at an item transition; that handover
/// is gone. Stream indexes belong to one media source and must be matched again for each episode.
struct MediaPlaybackContinuation {

    private let seriesID: String
    private let audio: MediaStream?
    private let subtitle: MediaStream?
    private let subtitlesOff: Bool

    /// Starkfin (Apple TV and iOS): a series' remembered choice (`StarkfinSeriesTracks`). It applies to any episode
    /// of the series, the one it was picked in included (NER-878; iOS since NER-900).
    init?(seriesID: String, audio: MediaStream?, subtitle: MediaStream?, subtitlesOff: Bool) {
        guard audio != nil || subtitle != nil || subtitlesOff else { return nil }

        self.seriesID = seriesID
        self.audio = audio
        self.subtitle = subtitle
        self.subtitlesOff = subtitlesOff
    }

    /// Starkfin (Apple TV and iOS): matched by `TrackMemoryMatching` (track selection spec, rule 4): by normalised
    /// language and forced flag, never landing on SDH or commentary unless that was remembered. When the remembered
    /// audio isn't in this episode, neither part applies, so a remembered "dub, subtitles off" can't leave the
    /// original language without subtitles.
    func selection(for item: BaseItemDto, in source: MediaSourceInfo) -> (audio: Int?, subtitle: Int?) {
        guard item.type == .episode, item.seriesID == seriesID else { return (nil, nil) }

        let streams = source.mediaStreams ?? []
        let audioStreams = streams
            .filter { $0.type == .audio && $0.isExternal != true }
            .compactMap { TrackSelectionStream($0) }
        let subtitleStreams = streams
            .filter { $0.type == .subtitle && $0.deliveryMethod != .drop }
            .compactMap { TrackSelectionStream($0) }

        let selection = TrackMemoryMatching.selection(
            audio: audio.flatMap { TrackSelectionStream($0) },
            subtitle: subtitle.flatMap { TrackSelectionStream($0) },
            subtitlesOff: subtitlesOff,
            audioStreams: audioStreams,
            subtitleStreams: subtitleStreams,
            defaultAudioIndex: source.defaultAudioStreamIndex,
            defaultSubtitleIndex: source.defaultSubtitleStreamIndex
        )

        return (selection.audio, selection.subtitle)
    }
}
