//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// The audio and subtitle tracks a profile last picked in a series, as the app's stream type (NER-878, NER-900).
public struct SeriesTrackMemory<Stream: Equatable & Sendable>: Equatable, Sendable {

    public var audio: Stream?
    /// `nil` with `subtitlesOff` when subtitles were turned off.
    public var subtitle: Stream?
    public var subtitlesOff: Bool

    public init(audio: Stream? = nil, subtitle: Stream? = nil, subtitlesOff: Bool = false) {
        self.audio = audio
        self.subtitle = subtitle
        self.subtitlesOff = subtitlesOff
    }

    public var isEmpty: Bool {
        audio == nil && subtitle == nil && !subtitlesOff
    }
}

/// A subtitle pick: a track, or Off.
public enum SeriesSubtitlePick<Stream: Equatable & Sendable>: Equatable, Sendable {
    case track(Stream)
    case off
}

/// Owner, 26 Nov (NER-900): a subtitle or audio choice made in a show applies to the whole show, whichever way the
/// next episode starts. It's stored whatever the profile's Jellyfin "Remember audio/subtitle selections" say. Nothing
/// else carries from one episode to the next (track selection spec, rule 4).
public enum SeriesTrackMemoryRules {

    /// `memory` after the viewer's picks. Only a kind that was picked is replaced: an episode's fallback for the
    /// other kind (such as Off where the chosen language is missing) is never stored.
    public static func remembering<Stream>(
        audio: Stream? = nil,
        subtitle: SeriesSubtitlePick<Stream>? = nil,
        in memory: SeriesTrackMemory<Stream>
    ) -> SeriesTrackMemory<Stream> {
        var memory = memory

        if let audio {
            memory.audio = audio
        }

        switch subtitle {
        case let .track(stream)?:
            memory.subtitle = stream
            memory.subtitlesOff = false

        case .off?:
            memory.subtitle = nil
            memory.subtitlesOff = true

        case nil:
            break
        }

        return memory
    }
}
