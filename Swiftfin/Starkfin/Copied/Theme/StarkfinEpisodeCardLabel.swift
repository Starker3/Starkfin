//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Theme/StarkfinEpisodeCardLabel.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

extension EnvironmentValues {

    /// Episode and season cards below this point are named by their show ("Bluey" over
    /// "S3:E10 · Magic", "Angelina Ballerina" over "Season 3"), including upstream `PosterButton`
    /// rows. On for Home and the library For You rows only.
    @Entry
    var starkfinEpisodeCardLabels: Bool = false
}

extension BaseItemDto {

    /// The Starkfin card label for an episode or a season, or `nil` for anything else (upstream's
    /// label; series cards keep their own name).
    var starkfinEpisodeCardLabel: EpisodeCardLabel? {
        switch type {
        case .episode?:
            EpisodeCardLabel.label(
                seriesName: seriesName,
                seasonNumber: parentIndexNumber,
                episodeNumber: indexNumber,
                episodeTitle: name
            )

        case .season?:
            EpisodeCardLabel.season(seriesName: seriesName, seasonName: name)

        default:
            nil
        }
    }
}
