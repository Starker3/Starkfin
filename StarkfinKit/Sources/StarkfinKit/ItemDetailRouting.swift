//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Where `NavigationRoute.item(item:)` sends an item on tvOS (spec 5.4).
public enum ItemDetailDestination: Equatable, Sendable {

    /// The Starkfin detail page for this item (movies, series, episodes).
    case starkfin
    /// The Starkfin page of the season's series, with that season selected.
    case seriesSeason(seriesID: String, seasonID: String)
    /// Upstream's `ItemView` (box sets, people, folders and everything else).
    case upstream
}

public enum ItemDetailRouting {

    /// - Parameters:
    ///   - itemType: Jellyfin `BaseItemKind` raw value, e.g. "Movie".
    public static func destination(itemType: String?, itemID: String?, seriesID: String?) -> ItemDetailDestination {
        guard let itemID, !itemID.isEmpty else { return .upstream }

        switch itemType {
        case "Movie", "Series", "Episode":
            return .starkfin

        case "Season":
            guard let seriesID, !seriesID.isEmpty else { return .upstream }

            return .seriesSeason(seriesID: seriesID, seasonID: itemID)

        default:
            return .upstream
        }
    }
}
