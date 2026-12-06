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

struct GenreRowsCacheTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let ttl = GenreRowsCache.timeToLive

    @Test
    func `fresh until the time-to-live`() {
        #expect(GenreRowsCache.isFresh(now, now: now))
        #expect(GenreRowsCache.isFresh(now.addingTimeInterval(-(ttl - 1)), now: now))
        #expect(!GenreRowsCache.isFresh(now.addingTimeInterval(-ttl), now: now))
        #expect(!GenreRowsCache.isFresh(now.addingTimeInterval(-ttl * 10), now: now))
    }

    @Test
    func `a stamp after now is not fresh`() {
        #expect(!GenreRowsCache.isFresh(now.addingTimeInterval(1), now: now))
        #expect(!GenreRowsCache.isFresh(now.addingTimeInterval(ttl * 24), now: now))
    }

    @Test
    func `time-to-live is short`() {
        #expect(ttl > 0)
        #expect(ttl <= 6 * 60 * 60)
    }

    @Test
    func `stored ranking is reused within the time-to-live`() {
        var rankings = GenreRankings()
        rankings.store(["Action", "Comedy", "Drama"], libraryID: "movies", now: now)

        #expect(rankings.genres(libraryID: "movies", now: now) == ["Action", "Comedy", "Drama"])
        #expect(rankings.genres(libraryID: "movies", now: now.addingTimeInterval(ttl - 1)) == ["Action", "Comedy", "Drama"])
        #expect(rankings.genres(libraryID: "movies", now: now.addingTimeInterval(ttl)) == nil)
        #expect(rankings.genres(libraryID: "shows", now: now) == nil)
    }

    @Test
    func `an empty ranking is reused too`() {
        var rankings = GenreRankings()
        rankings.store([], libraryID: "movies", now: now)

        #expect(rankings.genres(libraryID: "movies", now: now) == [])
    }

    @Test
    func `storing replaces the library and drops expired ones`() {
        var rankings = GenreRankings()
        rankings.store(["Old"], libraryID: "movies", now: now)
        rankings.store(["Kids"], libraryID: "shows", now: now.addingTimeInterval(ttl - 10))
        rankings.store(["New"], libraryID: "movies", now: now.addingTimeInterval(ttl))

        #expect(rankings.libraries.count == 2)
        #expect(rankings.genres(libraryID: "movies", now: now.addingTimeInterval(ttl)) == ["New"])
        #expect(rankings.genres(libraryID: "shows", now: now.addingTimeInterval(ttl)) == ["Kids"])

        rankings.store(["Music"], libraryID: "music", now: now.addingTimeInterval(ttl * 3))
        #expect(Array(rankings.libraries.keys) == ["music"])
    }

    @Test
    func `rankings survive encoding`() throws {
        var rankings = GenreRankings()
        rankings.store(["Action", "Comedy"], libraryID: "movies", now: now)

        let data = try JSONEncoder().encode(rankings)
        #expect(try JSONDecoder().decode(GenreRankings.self, from: data) == rankings)
    }

    @Test
    func `nothing loaded fetches every row`() {
        let plan = GenreRowsCache.rowPlan(ranking: ["Action", "Comedy", "Drama"], fetchedAt: [:], now: now)

        #expect(plan.genres == ["Action", "Comedy", "Drama"])
        #expect(plan.fetch == ["Action", "Comedy", "Drama"])
        #expect(plan.keep == [])
    }

    @Test
    func `unchanged fresh rows fetch nothing`() {
        let fetchedAt = ["Action": now, "Comedy": now.addingTimeInterval(-60), "Drama": now.addingTimeInterval(-(ttl - 1))]
        let plan = GenreRowsCache.rowPlan(ranking: ["Action", "Comedy", "Drama"], fetchedAt: fetchedAt, now: now)

        #expect(plan.fetch == [])
        #expect(plan.keep == ["Action", "Comedy", "Drama"])
    }

    @Test
    func `only new and expired rows are fetched`() {
        let fetchedAt = ["Action": now, "Comedy": now.addingTimeInterval(-ttl), "Horror": now]
        let plan = GenreRowsCache.rowPlan(ranking: ["Action", "Comedy", "Drama"], fetchedAt: fetchedAt, now: now)

        #expect(plan.genres == ["Action", "Comedy", "Drama"])
        #expect(plan.fetch == ["Comedy", "Drama"])
        #expect(plan.keep == ["Action"])
    }

    @Test
    func `a row fetched after now is fetched again`() {
        let plan = GenreRowsCache.rowPlan(ranking: ["Action"], fetchedAt: ["Action": now.addingTimeInterval(60)], now: now)

        #expect(plan.fetch == ["Action"])
    }

    @Test
    func `rows follow the ranking order, each genre once`() {
        let plan = GenreRowsCache.rowPlan(ranking: ["Drama", "Action", "Drama"], fetchedAt: ["Action": now], now: now)

        #expect(plan.genres == ["Drama", "Action"])
        #expect(plan.fetch == ["Drama"])
        #expect(plan.keep == ["Action"])
    }

    @Test
    func `an empty ranking shows no rows`() {
        let plan = GenreRowsCache.rowPlan(ranking: [], fetchedAt: ["Action": now], now: now)

        #expect(plan.genres == [])
        #expect(plan.fetch == [])
    }
}
