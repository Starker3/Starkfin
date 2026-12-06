//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

#if DEBUG
import Foundation

/// QA only: one title the Seerr stub knows (`StarkfinSeerrQAStore`).
struct StarkfinSeerrQATitle {

    let id: Int
    /// "movie", "tv" or "person".
    let type: String
    let name: String
    var overview: String?
    var posterPath: String?
    var backdropPath: String?
    /// The release date (movies) or first air date (shows).
    var date: String?
    /// Minutes.
    var runtime: Int?
    var voteAverage: Double?
    /// Shows: episode counts by season number (0 is Specials).
    var seasons: [Int: Int] = [:]
    /// The age rating Seerr reports: a country and its label.
    var rating: (country: String, label: String)?
    var adult = false
    /// `SeerrMediaStatus`, or `nil` when Seerr has never seen the title.
    var mediaStatus: Int?
    /// Shows: `SeerrMediaStatus` by season number.
    var seasonStatuses: [Int: Int] = [:]

    var key: String {
        "\(type)-\(id)"
    }
}

/// QA only: one request the Seerr stub knows.
struct StarkfinSeerrQARequest {

    let id: Int
    /// `SeerrRequestStatus`.
    let status: Int
    let type: String
    let tmdbID: Int
    let seasons: [Int]
    let userID: Int
    /// ISO 8601 with milliseconds, as Seerr sends it: these sort by time as strings.
    let createdAt: String
}

/// QA only (part 3 spec R9): what the Seerr stub starts with. The real titles are StarkfinKit's sanitised fixtures
/// (`SeerrFixtures`: public TMDB data, numeric ids); the "QA …" titles are made up, have no pictures, and cover each
/// badge and rule. User 1 is the QA user (`user-status`); user 4 is someone else in the household.
enum StarkfinSeerrQAFixtures {

    static let titles: [StarkfinSeerrQATitle] = [
        // From `SeerrFixtures`.
        StarkfinSeerrQATitle(
            id: 438_631,
            type: "movie",
            name: "Dune",
            overview: "Paul Atreides, a brilliant and gifted young man born into a great destiny beyond his understanding, must travel to the most dangerous planet in the universe.",
            posterPath: "/d5NXSklXo0qyIYkgV94XAgMIckC.jpg",
            backdropPath: "/iopYFB1b6Bh7FWZh3onQhph1sih.jpg",
            date: "2021-09-15",
            runtime: 155,
            voteAverage: 7.8,
            rating: ("AU", "M"),
            mediaStatus: 2
        ),
        StarkfinSeerrQATitle(
            id: 841,
            type: "movie",
            name: "Dune",
            posterPath: "/a3nDwAnKAl0jsSmsGaen3Mgg1Hd.jpg",
            date: "1984-12-14",
            runtime: 137,
            rating: ("AU", "PG"),
            mediaStatus: 5
        ),
        StarkfinSeerrQATitle(
            id: 693_134,
            type: "movie",
            name: "Dune: Part Two",
            date: "2024-02-27",
            runtime: 167,
            rating: ("AU", "M"),
            mediaStatus: 5
        ),
        StarkfinSeerrQATitle(
            id: 95396,
            type: "tv",
            name: "Severance",
            overview: "Mark leads a team of office workers whose memories have been surgically divided between their work and personal lives.",
            posterPath: "/pPHpeI2X1qEd1CS1SeyrdhZ4qnT.jpg",
            backdropPath: "/npD65vPa4vvn1ZHpp3o05A5vdKT.jpg",
            date: "2022-02-17",
            voteAverage: 8.4,
            seasons: [0: 2, 1: 9, 2: 10, 3: 10],
            rating: ("US", "TV-MA"),
            mediaStatus: 4,
            seasonStatuses: [1: 5]
        ),
        StarkfinSeerrQATitle(
            id: 90228,
            type: "tv",
            name: "Dune: Prophecy",
            overview: "Ten thousand years before the ascension of Paul Atreides, two Harkonnen sisters combat forces that threaten the future of humankind.",
            posterPath: "/9UOFL1J3XKFLZ0ZINmUrb1sgyVI.jpg",
            backdropPath: "/2Do7jTe1xFnzRwXkNvD3ZcdXmgq.jpg",
            date: "2024-11-17",
            voteAverage: 7.1,
            seasons: [1: 6],
            rating: ("US", "TV-MA")
        ),
        StarkfinSeerrQATitle(id: 137_427, type: "person", name: "Denis Villeneuve"),
        // Made up for QA.
        StarkfinSeerrQATitle(
            id: 900_101,
            type: "movie",
            name: "QA Declined Movie",
            overview: "A QA title whose request was declined.",
            date: "2025-03-01",
            runtime: 95,
            rating: ("AU", "M"),
            mediaStatus: 1
        ),
        StarkfinSeerrQATitle(
            id: 900_102,
            type: "movie",
            name: "QA Failed Movie",
            overview: "A QA title whose request failed.",
            date: "2025-04-01",
            runtime: 101,
            rating: ("AU", "M"),
            mediaStatus: 3
        ),
        StarkfinSeerrQATitle(id: 900_103, type: "movie", name: "QA Adult Movie", adult: true),
        StarkfinSeerrQATitle(
            id: 900_104,
            type: "movie",
            name: "QA Kids Movie",
            overview: "A QA title rated G.",
            date: "2025-06-01",
            runtime: 80,
            rating: ("AU", "G")
        ),
        StarkfinSeerrQATitle(
            id: 900_105,
            type: "movie",
            name: "QA Unrated Movie",
            overview: "A QA title with no rating.",
            date: "2025-07-01",
            runtime: 90
        ),
        StarkfinSeerrQATitle(
            id: 900_106,
            type: "movie",
            name: "QA Coming Soon Movie",
            overview: "A QA title that isn't out yet.",
            date: "2027-03-01",
            rating: ("AU", "PG")
        ),
        StarkfinSeerrQATitle(
            id: 900_107,
            type: "movie",
            name: "QA Approved Movie",
            overview: "A QA title approved and waiting.",
            date: "2025-08-01",
            runtime: 99,
            rating: ("AU", "PG"),
            mediaStatus: 3
        ),
        StarkfinSeerrQATitle(
            id: 900_108,
            type: "movie",
            name: "QA Removed Movie",
            overview: "A QA title that left the library.",
            date: "2024-09-01",
            runtime: 104,
            rating: ("AU", "M"),
            mediaStatus: 7
        ),
        StarkfinSeerrQATitle(
            id: 900_201,
            type: "tv",
            name: "QA Show Without Seasons",
            overview: "A QA show with specials only.",
            date: "2027-01-01",
            seasons: [0: 3]
        ),
        StarkfinSeerrQATitle(
            id: 900_202,
            type: "tv",
            name: "QA Processing Show",
            overview: "A QA show being downloaded.",
            date: "2023-05-01",
            seasons: [1: 8, 2: 8],
            rating: ("US", "TV-14"),
            mediaStatus: 3,
            seasonStatuses: [1: 3, 2: 3]
        ),
        // Stands in for staging's test shows and any show the stub doesn't know (plan ruling P2): Season 1 is in the
        // library, Season 2 waits for approval, Season 3 is open, and someone else's request for Season 4 was declined.
        StarkfinSeerrQATitle(
            id: StarkfinSeerrQAStub.standInSeriesTMDBID,
            type: "tv",
            name: "QA Stand-in Show",
            overview: "Seerr's view of a staging test show: Season 1 is on the server, Seasons 2 to 4 aren't.",
            date: "2020-01-01",
            seasons: [1: 8, 2: 8, 3: 8, 4: 8],
            rating: ("US", "TV-PG"),
            mediaStatus: 4,
            seasonStatuses: [1: 5, 2: 2]
        ),
    ]

    static let requests: [StarkfinSeerrQARequest] = [
        StarkfinSeerrQARequest(
            id: 31,
            status: 1,
            type: "movie",
            tmdbID: 438_631,
            seasons: [],
            userID: 1,
            createdAt: "2026-11-18T09:30:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 50,
            status: 5,
            type: "movie",
            tmdbID: 693_134,
            seasons: [],
            userID: 1,
            createdAt: "2026-10-01T12:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 52,
            status: 2,
            type: "tv",
            tmdbID: 95396,
            seasons: [2],
            userID: 4,
            createdAt: "2026-10-21T08:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 55,
            status: 2,
            type: "tv",
            tmdbID: 95396,
            seasons: [1],
            userID: 1,
            createdAt: "2026-10-15T08:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 56,
            status: 3,
            type: "movie",
            tmdbID: 900_101,
            seasons: [],
            userID: 1,
            createdAt: "2026-11-10T10:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 57,
            status: 4,
            type: "movie",
            tmdbID: 900_102,
            seasons: [],
            userID: 1,
            createdAt: "2026-11-12T10:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 58,
            status: 2,
            type: "tv",
            tmdbID: 900_202,
            seasons: [1, 2],
            userID: 1,
            createdAt: "2026-11-14T10:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 59,
            status: 1,
            type: "tv",
            tmdbID: 990_001,
            seasons: [2],
            userID: 1,
            createdAt: "2026-11-16T10:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 60,
            status: 3,
            type: "tv",
            tmdbID: 990_001,
            seasons: [4],
            userID: 4,
            createdAt: "2026-11-05T10:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 61,
            status: 2,
            type: "movie",
            tmdbID: 900_107,
            seasons: [],
            userID: 1,
            createdAt: "2026-11-17T10:00:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 62,
            status: 5,
            type: "movie",
            tmdbID: 900_108,
            seasons: [],
            userID: 1,
            createdAt: "2026-09-01T10:00:00.000Z"
        ),
    ]

    /// Each Discover row's titles, by its path after the proxy's `jellyseerr/` (`SeerrDiscoverRow.path`).
    static let discover: [String: [String]] = [
        "discover/trending": ["movie-693134", "tv-95396", "tv-90228", "movie-438631", "movie-900103"],
        "discover/movies": ["movie-438631", "movie-841", "movie-693134", "movie-900104", "movie-900105"],
        "discover/tv": ["tv-95396", "tv-90228", "tv-900202", "tv-900201"],
        "discover/movies/upcoming": ["movie-900106"],
    ]
}
#endif
