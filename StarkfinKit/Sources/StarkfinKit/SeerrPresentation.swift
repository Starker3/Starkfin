//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// TMDB image URLs at display size (A10X: never decode originals).
public enum TMDBImage {

    public enum Size: String, Sendable {
        /// Poster cards in rows and grids (about 240 pt wide).
        case poster = "w342"
        /// The request detail page's poster.
        case largePoster = "w500"
        /// The request detail page's backdrop.
        case backdrop = "w1280"
    }

    public static let baseURL = "https://image.tmdb.org/t/p/"

    /// `nil` for a missing or blank path. A whole https address is used as it is: a Seerr that hosts its own
    /// pictures sends those (the App Review server's stand-in Seerr). Seerr itself only sends TMDB paths.
    public static func url(path: String?, size: Size) -> URL? {
        guard let path = path?.trimmingCharacters(in: .whitespaces), !path.isEmpty else { return nil }

        if path.lowercased().hasPrefix("https://") {
            return URL(string: path)
        }

        let rooted = path.hasPrefix("/") ? path : "/" + path
        return URL(string: baseURL + size.rawValue + rooted)
    }
}

extension HeroMetadata {

    private static let ticksPerMinute = 600_000_000

    /// The request detail page's details line, in the same format as the Jellyfin detail page:
    /// "2021 · 2h 35m · ★ 7.8" (movies) or "2022 · 2 Seasons · ★ 8.4" (shows).
    public init(seerr details: SeerrMediaDetails, mediaType: SeerrMediaType) {
        switch mediaType {
        case .movie:
            self.init(
                kind: .movie,
                year: Self.year(from: details.releaseDate),
                runtimeTicks: details.runtime.map { $0 * Self.ticksPerMinute },
                communityRating: details.voteAverage
            )

        case .tv:
            let regularSeasons = (details.seasons ?? []).count(where: { $0.seasonNumber > 0 })

            self.init(
                kind: .series,
                year: Self.year(from: details.firstAirDate),
                seasonCount: details.numberOfSeasons ?? (regularSeasons > 0 ? regularSeasons : nil),
                communityRating: details.voteAverage
            )
        }
    }

    /// The year from "2021-09-15".
    static func year(from date: String?) -> Int? {
        guard let date, date.count >= 4 else { return nil }

        return Int(date.prefix(4))
    }
}
