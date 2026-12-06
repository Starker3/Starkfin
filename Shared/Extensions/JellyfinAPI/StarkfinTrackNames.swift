//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import JellyfinAPI
import StarkfinKit

/// Plain track names for the menus that list `MediaStream`s (NER-1064): the language, a qualifier only where it says
/// something, never the format ("English - SUBRIP"). The rules are `TrackLabels`'; this maps the streams to it with
/// each platform's `TrackStream.init(stream:)`. Pass a title's whole list of tracks, so a name that two tracks share
/// gets what tells them apart.
enum StarkfinTrackNames {

    /// The name of each audio stream, by its Jellyfin index.
    static func audio(_ streams: [MediaStream]) -> [Int: String] {
        names(TrackLabels.audio(streams.compactMap(TrackStream.init(stream:))))
    }

    /// The name of each subtitle stream, by its Jellyfin index.
    static func subtitles(_ streams: [MediaStream]) -> [Int: String] {
        names(TrackLabels.subtitles(streams.compactMap(TrackStream.init(stream:))))
    }

    private static func names(_ choices: [TrackChoice]) -> [Int: String] {
        choices.reduce(into: [:]) { result, choice in
            if let title = choice.title {
                result[choice.index] = title
            }
        }
    }
}
