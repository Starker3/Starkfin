//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Sanitised Seerr responses in the shapes the Jellyfin Enhanced proxy returns (spec 7).
/// Public TMDB data and numeric ids only: no usernames, emails, avatars or tokens.
enum SeerrFixtures {

    static let userStatus = Data(#"""
    {"active":true,"userFound":true,"jellyseerrUserId":"1","reason":"linked","canRequestAdvanced":true}
    """#.utf8)

    static let userStatusInactive = Data(#"""
    {"active":false}
    """#.utf8)

    static let search = Data(#"""
    {
      "page": 1,
      "totalPages": 3,
      "totalResults": 52,
      "results": [
        {
          "id": 438631,
          "mediaType": "movie",
          "title": "Dune",
          "originalTitle": "Dune",
          "overview": "Paul Atreides, a brilliant and gifted young man born into a great destiny beyond his understanding, must travel to the most dangerous planet in the universe.",
          "posterPath": "/d5NXSklXo0qyIYkgV94XAgMIckC.jpg",
          "backdropPath": "/iopYFB1b6Bh7FWZh3onQhph1sih.jpg",
          "releaseDate": "2021-09-15",
          "voteAverage": 7.8,
          "genreIds": [878, 12],
          "mediaInfo": {"id": 12, "tmdbId": 438631, "status": 2, "status4k": 1}
        },
        {
          "id": 90228,
          "mediaType": "tv",
          "name": "Dune: Prophecy",
          "overview": "Ten thousand years before the ascension of Paul Atreides, two Harkonnen sisters combat forces that threaten the future of humankind.",
          "posterPath": "/9UOFL1J3XKFLZ0ZINmUrb1sgyVI.jpg",
          "backdropPath": "/2Do7jTe1xFnzRwXkNvD3ZcdXmgq.jpg",
          "firstAirDate": "2024-11-17",
          "voteAverage": 7.1
        },
        {
          "id": 137427,
          "mediaType": "person",
          "name": "Denis Villeneuve",
          "profilePath": "/zdDx9Xs93UIrJFWYApYR28J8M6b.jpg"
        },
        {
          "id": 841,
          "mediaType": "movie",
          "title": "Dune",
          "posterPath": "/a3nDwAnKAl0jsSmsGaen3Mgg1Hd.jpg",
          "releaseDate": "1984-12-14",
          "mediaInfo": {"id": 13, "tmdbId": 841, "status": 5, "status4k": 1}
        }
      ]
    }
    """#.utf8)

    static let movie = Data(#"""
    {
      "id": 438631,
      "adult": false,
      "imdbId": "tt1160419",
      "title": "Dune",
      "originalTitle": "Dune",
      "overview": "Paul Atreides, a brilliant and gifted young man born into a great destiny beyond his understanding, must travel to the most dangerous planet in the universe.",
      "posterPath": "/d5NXSklXo0qyIYkgV94XAgMIckC.jpg",
      "backdropPath": "/iopYFB1b6Bh7FWZh3onQhph1sih.jpg",
      "releaseDate": "2021-09-15",
      "runtime": 155,
      "status": "Released",
      "tagline": "It begins.",
      "voteAverage": 7.8,
      "voteCount": 12000,
      "genres": [{"id": 878, "name": "Science Fiction"}, {"id": 12, "name": "Adventure"}],
      "credits": {"cast": [], "crew": []},
      "externalIds": {"imdbId": "tt1160419"},
      "onUserWatchlist": false,
      "mediaInfo": {
        "id": 12,
        "tmdbId": 438631,
        "status": 2,
        "status4k": 1,
        "requests": [
          {
            "id": 31,
            "status": 1,
            "type": "movie",
            "is4k": false,
            "createdAt": "2026-10-20T18:04:11.000Z",
            "requestedBy": {"id": 1, "userType": 3, "permissions": 32}
          }
        ]
      }
    }
    """#.utf8)

    static let tv = Data(#"""
    {
      "id": 95396,
      "name": "Severance",
      "originalName": "Severance",
      "overview": "Mark leads a team of office workers whose memories have been surgically divided between their work and personal lives.",
      "posterPath": "/pPHpeI2X1qEd1CS1SeyrdhZ4qnT.jpg",
      "backdropPath": "/npD65vPa4vvn1ZHpp3o05A5vdKT.jpg",
      "firstAirDate": "2022-02-17",
      "numberOfSeasons": 3,
      "status": "Returning Series",
      "voteAverage": 8.4,
      "genres": [{"id": 18, "name": "Drama"}, {"id": 9648, "name": "Mystery"}],
      "seasons": [
        {"id": 1, "seasonNumber": 0, "name": "Specials", "episodeCount": 2},
        {"id": 2, "seasonNumber": 1, "name": "Season 1", "episodeCount": 9},
        {"id": 3, "seasonNumber": 2, "name": "Season 2", "episodeCount": 10},
        {"id": 4, "seasonNumber": 3, "name": "Season 3", "episodeCount": 10}
      ],
      "mediaInfo": {
        "id": 40,
        "tmdbId": 95396,
        "status": 4,
        "status4k": 1,
        "jellyfinMediaId": "8a3c5f0e2b6d4e1f9a7b3c5d6e7f8a9b",
        "seasons": [
          {"id": 7, "seasonNumber": 1, "status": 5, "status4k": 1}
        ],
        "requests": [
          {
            "id": 52,
            "status": 2,
            "type": "tv",
            "createdAt": "2026-10-21T08:00:00.000Z",
            "seasons": [{"id": 9, "seasonNumber": 2, "status": 2}],
            "requestedBy": {"id": 4}
          }
        ]
      }
    }
    """#.utf8)

    /// Newest first, as the server sends it; user 1's and user 4's requests mixed.
    static let requests = Data(#"""
    {
      "pageInfo": {"pages": 1, "pageSize": 100, "results": 3, "page": 1},
      "results": [
        {
          "id": 53,
          "status": 1,
          "type": "movie",
          "is4k": false,
          "createdAt": "2026-10-22T09:30:00.000Z",
          "updatedAt": "2026-10-22T09:30:00.000Z",
          "seasonCount": 0,
          "seasons": [],
          "requestedBy": {"id": 1, "userType": 3, "permissions": 32, "requestCount": 3},
          "modifiedBy": null,
          "media": {"id": 12, "tmdbId": 438631, "mediaType": "movie", "status": 2}
        },
        {
          "id": 52,
          "status": 2,
          "type": "tv",
          "is4k": false,
          "createdAt": "2026-10-21T08:00:00.000Z",
          "seasonCount": 1,
          "seasons": [{"id": 9, "seasonNumber": 2, "status": 2}],
          "requestedBy": {"id": 4},
          "modifiedBy": {"id": 1},
          "media": {"id": 40, "tmdbId": 95396, "mediaType": "tv", "status": 4}
        },
        {
          "id": 50,
          "status": 5,
          "type": "movie",
          "is4k": false,
          "createdAt": "2026-10-01T12:00:00.000Z",
          "seasons": [],
          "requestedBy": {"id": 1},
          "media": {
            "id": 30,
            "tmdbId": 693134,
            "mediaType": "movie",
            "status": 5,
            "jellyfinMediaId": "0f1e2d3c4b5a69788796a5b4c3d2e1f0"
          }
        }
      ]
    }
    """#.utf8)

    /// The reply to `POST request` for a user whose requests need approval.
    static let createdRequest = Data(#"""
    {
      "id": 54,
      "status": 1,
      "type": "movie",
      "is4k": false,
      "createdAt": "2026-10-28T10:00:00.000Z",
      "requestedBy": {"id": 1},
      "media": {"id": 12, "tmdbId": 438631, "mediaType": "movie", "status": 2}
    }
    """#.utf8)
}
