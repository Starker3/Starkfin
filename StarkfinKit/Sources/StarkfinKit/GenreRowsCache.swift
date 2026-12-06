//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A library's For You genres (`GenreRows.top`) and when they were counted.
public struct GenreRanking: Codable, Equatable, Sendable {

    public var genres: [String]
    public var countedAt: Date

    public init(genres: [String], countedAt: Date) {
        self.genres = genres
        self.countedAt = countedAt
    }
}

/// A profile's genre rankings by library ID. Stored on the TV, so a cold start within
/// `GenreRowsCache.timeToLive` doesn't count every genre again (NER-823).
public struct GenreRankings: Codable, Equatable, Sendable {

    public private(set) var libraries: [String: GenreRanking]

    public init(libraries: [String: GenreRanking] = [:]) {
        self.libraries = libraries
    }

    /// The library's genres while they're fresh, otherwise `nil` (count again).
    public func genres(libraryID: String, now: Date) -> [String]? {
        guard let ranking = libraries[libraryID],
              GenreRowsCache.isFresh(ranking.countedAt, now: now) else { return nil }

        return ranking.genres
    }

    /// Stores the library's genres counted `now`, and drops every ranking that has expired.
    public mutating func store(_ genres: [String], libraryID: String, now: Date) {
        libraries = libraries.filter { GenreRowsCache.isFresh($0.value.countedAt, now: now) }
        libraries[libraryID] = GenreRanking(genres: genres, countedAt: now)
    }
}

/// How long For You reuses a genre ranking and the genre rows built from it (NER-823).
public enum GenreRowsCache {

    /// Long enough that reopening For You, or the app, in one evening's viewing doesn't count or
    /// fetch again; short enough that a new genre shows up the same day.
    public static let timeToLive: TimeInterval = 60 * 60

    /// Which genre rows to show and which of them to fetch.
    public struct RowPlan: Equatable, Sendable {

        /// Every row to show, in ranking order, each genre once.
        public let genres: [String]
        /// The rows to fetch: not loaded yet, or loaded longer ago than the time-to-live.
        public let fetch: [String]

        /// The rows shown as they are, not fetched (and so not redrawn).
        public var keep: [String] {
            genres.filter { !fetch.contains($0) }
        }

        public init(genres: [String], fetch: [String]) {
            self.genres = genres
            self.fetch = fetch
        }
    }

    /// True while `date` is less than `timeToLive` ago. A date after `now` (the clock moved back) is
    /// not fresh, so it's replaced rather than kept until the clock catches up.
    public static func isFresh(_ date: Date, now: Date, timeToLive: TimeInterval = timeToLive) -> Bool {
        date <= now && now.timeIntervalSince(date) < timeToLive
    }

    /// `fetchedAt`: when each loaded row last fetched items. A row whose last fetch failed or came back
    /// empty shouldn't be in it, so it's fetched again next time. Rows missing from `ranking` are dropped.
    public static func rowPlan(
        ranking: [String],
        fetchedAt: [String: Date],
        now: Date,
        timeToLive: TimeInterval = timeToLive
    ) -> RowPlan {
        var seen = Set<String>()
        let genres = ranking.filter { seen.insert($0).inserted }
        let fetch = genres.filter { genre in
            guard let date = fetchedAt[genre] else { return true }

            return !isFresh(date, now: now, timeToLive: timeToLive)
        }

        return RowPlan(genres: genres, fetch: fetch)
    }
}
