//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Home/StarkfinHeroView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit

extension HeroMetadata {

    /// Maps a Jellyfin item to plain values for `HeroMetadataFormatter` (StarkfinKit has no JellyfinAPI). The Apple
    /// TV's mapping, which lives in its hero view.
    init(item: BaseItemDto) {
        let kind: Kind = switch item.type {
        case .movie?:
            .movie
        case .series?:
            .series
        case .episode?:
            .episode
        default:
            .other
        }

        self.init(
            kind: kind,
            year: item.productionYear,
            runtimeTicks: item.runTimeTicks,
            seasonCount: item.childCount,
            officialRating: item.officialRating,
            communityRating: item.communityRating.map { Double($0) },
            criticRating: item.criticRating.map { Double($0) },
            seasonNumber: item.parentIndexNumber,
            episodeNumber: item.indexNumber,
            episodeTitle: item.name
        )
    }
}
