//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The Discover rows on the Requests page (M6), in page order. Each is Seerr's first page of a discover list.
public enum SeerrDiscoverRow: String, CaseIterable, Identifiable, Sendable {

    case trending
    case popularMovies
    case popularSeries
    case upcomingMovies

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .trending: "Trending"
        case .popularMovies: "Popular movies"
        case .popularSeries: "Popular series"
        case .upcomingMovies: "Coming soon"
        }
    }

    /// The path after the Jellyfin Enhanced proxy's `jellyseerr/`. Each one is a read-only GET.
    public var path: String {
        switch self {
        case .trending: "discover/trending"
        case .popularMovies: "discover/movies"
        case .popularSeries: "discover/tv"
        case .upcomingMovies: "discover/movies/upcoming"
        }
    }
}

public enum SeerrDiscoverRules {

    /// Seerr's lists change slowly, and the proxy caches them for 10 minutes anyway.
    public static let timeToLive: TimeInterval = 30 * 60

    /// Seerr's lists aren't filtered by age rating, so only Full profiles get them (owner decision, 2 Nov).
    public static func showsRows(for profileType: ProfileType) -> Bool {
        profileType == .full
    }

    /// Movies and shows only (no people), without adult titles, without repeats. Titles already in the
    /// library stay: their badge says so and selecting one opens it.
    public static func titles(_ results: [SeerrSearchResult]) -> [SeerrSearchResult] {
        var seen: Set<String> = []

        return results.filter { result in
            guard result.type != nil, result.adult != true else { return false }

            return seen.insert(result.rowID).inserted
        }
    }

    /// A Discover card's label. The rows are kept for `timeToLive` (and the proxy caches them too), so a
    /// title requested since they were fetched still looks unrequested. The user's own matching request
    /// is re-read every time the page appears, so its title's status wins when it has one.
    /// `myRequests` is newest first.
    public static func badge(for result: SeerrSearchResult, myRequests: [SeerrMediaRequest]) -> SeerrBadge? {
        let request = myRequests.first { $0.media?.tmdbId == result.id && $0.type == result.mediaType }

        return SeerrStatusMapping.searchBadge(mediaStatus: request?.media?.status ?? result.mediaInfo?.status)
    }

    /// True when the rows were never fetched, or longer ago than `timeToLive`. A fetch dated after `now`
    /// (the clock moved back) counts as stale.
    public static func needsRefresh(fetchedAt: Date?, now: Date) -> Bool {
        guard let fetchedAt else { return true }

        return !GenreRowsCache.isFresh(fetchedAt, now: now, timeToLive: timeToLive)
    }
}
