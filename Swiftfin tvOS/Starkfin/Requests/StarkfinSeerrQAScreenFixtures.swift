//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

#if DEBUG
import Foundation

/// QA only: the Seerr stub's titles for App Store screenshots (`-StarkfinQASeerrFixtures screens`). Every title, plot
/// and picture is made up, and none is in the screenshot server's library. Their pictures are files in the folder given
/// by `-StarkfinQASeerrImageDir`, named by the paths below; the stub serves them in place of TMDB's.
/// My requests: one pending approval, one approved and processing, one available. The rest can be requested.
enum StarkfinSeerrQAScreenFixtures {

    static let titles: [StarkfinSeerrQATitle] = [
        StarkfinSeerrQATitle(
            id: 910_001,
            type: "movie",
            name: "Paper Comets",
            overview: "When their grandmother's seaside town cancels its last kite festival, two siblings set out to build the biggest kite anyone has ever flown, and to prove the old stories about the night sky were true.",
            posterPath: "/paper-comets-poster.jpg",
            backdropPath: "/paper-comets-backdrop.jpg",
            date: "2025-07-18",
            runtime: 98,
            voteAverage: 7.6,
            rating: ("US", "PG")
        ),
        StarkfinSeerrQATitle(
            id: 910_002,
            type: "movie",
            name: "The Cartographer's Winter",
            overview: "Snowed into a mountain cabin for one long winter, an ageing map-maker races to finish the chart of a valley that is about to disappear beneath a new reservoir, helped by the young surveyor sent to close her down.",
            posterPath: "/cartographers-winter-poster.jpg",
            backdropPath: "/cartographers-winter-backdrop.jpg",
            date: "2024-11-08",
            runtime: 124,
            voteAverage: 7.9,
            rating: ("US", "PG-13"),
            mediaStatus: 2
        ),
        StarkfinSeerrQATitle(
            id: 910_101,
            type: "tv",
            name: "Kettlewick",
            overview: "In a canal town where everyone knows everyone's business, a lock-keeper's daughter returns home to find a narrowboat adrift with no one aboard, and a town that would rather nobody asked why.",
            posterPath: "/kettlewick-poster.jpg",
            backdropPath: "/kettlewick-backdrop.jpg",
            date: "2025-02-09",
            voteAverage: 8.2,
            seasons: [1: 8, 2: 8],
            rating: ("US", "TV-14")
        ),
        StarkfinSeerrQATitle(
            id: 910_102,
            type: "tv",
            name: "Hollowmere",
            overview: "Every hundred years the lake at the heart of the old forest gives back what it has taken. This time it returns a girl who insists she has only been gone a day.",
            posterPath: "/hollowmere-poster.jpg",
            backdropPath: "/hollowmere-backdrop.jpg",
            date: "2026-03-15",
            voteAverage: 7.7,
            seasons: [1: 10],
            rating: ("US", "TV-14"),
            mediaStatus: 3,
            seasonStatuses: [1: 3]
        ),
        StarkfinSeerrQATitle(
            id: 910_003,
            type: "movie",
            name: "Last Train to Calder Bay",
            overview: "On the final run of a northern sleeper line, a retired railway detective has until the coast to work out which of the eleven passengers stole a famous painting, and which one wants him off the train.",
            posterPath: "/calder-bay-poster.jpg",
            backdropPath: "/calder-bay-backdrop.jpg",
            date: "2023-10-20",
            runtime: 109,
            voteAverage: 7.3,
            rating: ("US", "PG-13"),
            mediaStatus: 5
        ),
        StarkfinSeerrQATitle(
            id: 910_103,
            type: "tv",
            name: "The Tidewater Kitchen",
            overview: "A harbourside kitchen opens its doors each week to cook with whatever the morning boats bring in: simple seasonal recipes, local growers and a long table at the end of every episode.",
            posterPath: "/tidewater-kitchen-poster.jpg",
            backdropPath: "/tidewater-kitchen-backdrop.jpg",
            date: "2024-04-06",
            voteAverage: 7.8,
            seasons: [1: 10, 2: 10, 3: 8],
            rating: ("US", "TV-G")
        ),
        StarkfinSeerrQATitle(
            id: 910_004,
            type: "movie",
            name: "Orbit of Small Things",
            overview: "A tiny maintenance robot left behind on a rooftop garden decides to fix the broken satellite that keeps its city's lights on, with help from a sleepless eleven-year-old and a very old telescope.",
            posterPath: "/orbit-small-things-poster.jpg",
            backdropPath: "/orbit-small-things-backdrop.jpg",
            date: "2026-06-12",
            runtime: 94,
            voteAverage: 7.5,
            rating: ("US", "PG")
        ),
        StarkfinSeerrQATitle(
            id: 910_005,
            type: "movie",
            name: "The Brass Aviary",
            overview: "An apprentice clockmaker inherits a greenhouse full of mechanical birds, and discovers that each one remembers a song from a city that vanished a century ago.",
            posterPath: "/brass-aviary-poster.jpg",
            backdropPath: "/brass-aviary-backdrop.jpg",
            date: "2027-04-02",
            rating: ("US", "PG")
        ),
    ]

    /// User 1 is the screenshot user (`user-status`).
    static let requests: [StarkfinSeerrQARequest] = [
        StarkfinSeerrQARequest(
            id: 201,
            status: 1,
            type: "movie",
            tmdbID: 910_002,
            seasons: [],
            userID: 1,
            createdAt: "2026-12-05T19:20:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 202,
            status: 2,
            type: "tv",
            tmdbID: 910_102,
            seasons: [1],
            userID: 1,
            createdAt: "2026-12-02T08:45:00.000Z"
        ),
        StarkfinSeerrQARequest(
            id: 203,
            status: 5,
            type: "movie",
            tmdbID: 910_003,
            seasons: [],
            userID: 1,
            createdAt: "2026-11-27T20:10:00.000Z"
        ),
    ]

    /// Each Discover row's titles, by its path after the proxy's `jellyseerr/` (`SeerrDiscoverRow.path`).
    static let discover: [String: [String]] = [
        "discover/trending": ["tv-910101", "movie-910001", "movie-910002", "tv-910103", "movie-910004", "tv-910102"],
        "discover/movies": ["movie-910004", "movie-910001", "movie-910003", "movie-910002"],
        "discover/tv": ["tv-910103", "tv-910101", "tv-910102"],
        "discover/movies/upcoming": ["movie-910005"],
    ]
}
#endif
