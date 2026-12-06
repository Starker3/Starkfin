//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Detail/StarkfinItemDetailRoute.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

@MainActor
extension NavigationRoute {

    /// The Starkfin route for an item, or `nil` to keep upstream's `ItemView` (spec 5.4).
    /// Movies, series and episodes get the Starkfin page; a season opens its series' page with
    /// that season selected. Called from `NavigationRoute.item(item:)` on tvOS.
    static func starkfinItem(item: BaseItemDto) -> NavigationRoute? {
        switch ItemDetailRouting.destination(
            itemType: item.type?.rawValue,
            itemID: item.id,
            seriesID: item.seriesID
        ) {
        case .starkfin:
            let provider = StarkfinItemDetailProvider(item: item)

            return NavigationRoute(
                id: "item-\(item.id ?? "Unknown")",
                withNamespace: { .push(.zoom(sourceID: "item", namespace: $0)) }
            ) {
                StarkfinItemDetailView(provider: provider)
            }

        case let .seriesSeason(seriesID, seasonID):
            let series = BaseItemDto(id: seriesID, name: item.seriesName, type: .series)
            let provider = StarkfinItemDetailProvider(item: series, initialSeasonID: seasonID)

            return NavigationRoute(
                id: "item-\(seriesID)-season-\(seasonID)",
                withNamespace: { .push(.zoom(sourceID: "item", namespace: $0)) }
            ) {
                StarkfinItemDetailView(provider: provider)
            }

        case .upstream:
            return nil
        }
    }
}
