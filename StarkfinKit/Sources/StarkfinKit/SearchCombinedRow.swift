//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Search's library results: a few movies and shows share one row, each poster badged with its type,
/// instead of two short rows (e.g. "Voyager" finding one film and one series).
public enum SearchCombinedRow {

    /// The most titles, movies and shows together, that share a row.
    public static let limit = 3

    public static func combines(movies: Int, series: Int) -> Bool {
        movies > 0 && series > 0 && movies + series <= limit
    }

    /// iOS (NER-984): at least two of movies, shows and episodes have results, and together there are at most `limit`.
    /// The Apple TV keeps `combines(movies:series:)` until the owner has checked it.
    public static func combines(movies: Int, series: Int, episodes: Int) -> Bool {
        let typesWithResults = [movies, series, episodes].count(where: { $0 > 0 })
        return typesWithResults >= 2 && movies + series + episodes <= limit
    }

    /// The poster badge for a Jellyfin item type (`BaseItemKind` raw value), or `nil` for no badge.
    public static func badge(forItemType itemType: String?) -> String? {
        switch itemType {
        case "Movie": "Movie"
        case "Series": "TV show"
        case "Episode": "Episode"
        default: nil
        }
    }
}
