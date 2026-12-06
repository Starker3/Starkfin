//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

struct SeerrDiscoverTests {

    // MARK: Rows

    @Test
    func `rows come in page order with their proxy paths`() {
        #expect(SeerrDiscoverRow.allCases == [.trending, .popularMovies, .popularSeries, .upcomingMovies])
        #expect(SeerrDiscoverRow.allCases.map(\.path) == [
            "discover/trending",
            "discover/movies",
            "discover/tv",
            "discover/movies/upcoming",
        ])
        #expect(SeerrDiscoverRow.allCases.map(\.title) == ["Trending", "Popular movies", "Popular series", "Coming soon"])
    }

    // MARK: Who sees them

    @Test
    func `only full profiles see discover rows`() {
        #expect(SeerrDiscoverRules.showsRows(for: .full))
        #expect(!SeerrDiscoverRules.showsRows(for: .restricted))
    }

    // MARK: Titles

    @Test
    func `titles keep movies and shows, including available ones`() {
        let results = [
            SeerrSearchResult(id: 1, mediaType: "movie", title: "A"),
            SeerrSearchResult(id: 2, mediaType: "tv", name: "B", mediaInfo: SeerrMediaInfo(status: SeerrMediaStatus.available.rawValue)),
            SeerrSearchResult(id: 3, mediaType: "person", name: "C"),
            SeerrSearchResult(id: 4, mediaType: "collection", name: "D"),
        ]

        #expect(SeerrDiscoverRules.titles(results).map(\.rowID) == ["movie-1", "tv-2"])
    }

    @Test
    func `titles drop adult results and repeats`() {
        let results = [
            SeerrSearchResult(id: 1, mediaType: "movie", title: "A", adult: true),
            SeerrSearchResult(id: 2, mediaType: "movie", title: "B", adult: false),
            SeerrSearchResult(id: 2, mediaType: "movie", title: "B"),
            SeerrSearchResult(id: 2, mediaType: "tv", name: "B"),
        ]

        #expect(SeerrDiscoverRules.titles(results).map(\.rowID) == ["movie-2", "tv-2"])
    }

    @Test
    func `adult decodes and defaults to unknown`() throws {
        let json = Data(#"{"results":[{"id":1,"mediaType":"movie","adult":true},{"id":2,"mediaType":"tv"}]}"#.utf8)
        let page = try JSONDecoder().decode(SeerrSearchPage.self, from: json)

        #expect(page.results.map(\.adult) == [true, nil])
    }

    // MARK: Refresh

    @Test
    func `rows refresh when never fetched or older than the time to live`() {
        let now = Date(timeIntervalSince1970: 1_000_000)

        #expect(SeerrDiscoverRules.needsRefresh(fetchedAt: nil, now: now))
        #expect(!SeerrDiscoverRules.needsRefresh(fetchedAt: now.addingTimeInterval(-29 * 60), now: now))
        #expect(SeerrDiscoverRules.needsRefresh(fetchedAt: now.addingTimeInterval(-30 * 60), now: now))
        // The clock moved back: fetch again rather than wait for it to catch up.
        #expect(SeerrDiscoverRules.needsRefresh(fetchedAt: now.addingTimeInterval(60), now: now))
    }

    // MARK: Badge

    private func request(_ type: String, tmdbID: Int, mediaStatus: SeerrMediaStatus?) -> SeerrMediaRequest {
        SeerrMediaRequest(
            id: tmdbID,
            status: SeerrRequestStatus.pending.rawValue,
            type: type,
            media: SeerrMediaInfo(status: mediaStatus?.rawValue, tmdbId: tmdbID)
        )
    }

    @Test
    func `a title the user just requested shows their request's status`() {
        // Discover fetched it before the request: nobody had asked for it.
        let result = SeerrSearchResult(id: 42, mediaType: "tv")

        let pending = [request("tv", tmdbID: 42, mediaStatus: .pending)]
        #expect(SeerrDiscoverRules.badge(for: result, myRequests: pending) == .requested)

        let approved = [request("tv", tmdbID: 42, mediaStatus: .processing)]
        #expect(SeerrDiscoverRules.badge(for: result, myRequests: approved) == .processing)
    }

    @Test
    func `the request's status is newer than discover's`() {
        let result = SeerrSearchResult(id: 7, mediaType: "movie", mediaInfo: SeerrMediaInfo(status: SeerrMediaStatus.pending.rawValue))

        #expect(SeerrDiscoverRules.badge(for: result, myRequests: [request("movie", tmdbID: 7, mediaStatus: .available)]) == .available)
    }

    @Test
    func `requests for other titles leave discover's status alone`() {
        let result = SeerrSearchResult(id: 7, mediaType: "movie", mediaInfo: SeerrMediaInfo(status: SeerrMediaStatus.processing.rawValue))
        let others = [
            request("tv", tmdbID: 7, mediaStatus: .available), // same TMDB id, but a show
            request("movie", tmdbID: 8, mediaStatus: .available),
        ]

        #expect(SeerrDiscoverRules.badge(for: result, myRequests: others) == .processing)
        #expect(SeerrDiscoverRules.badge(for: SeerrSearchResult(id: 9, mediaType: "movie"), myRequests: others) == nil)
    }

    @Test
    func `a request without media status keeps discover's status`() {
        let result = SeerrSearchResult(id: 7, mediaType: "movie", mediaInfo: SeerrMediaInfo(status: SeerrMediaStatus.pending.rawValue))

        #expect(SeerrDiscoverRules.badge(for: result, myRequests: [request("movie", tmdbID: 7, mediaStatus: nil)]) == .requested)
    }
}
