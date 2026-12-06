//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// Seerr responses from the Jellyfin Enhanced proxy (`/JellyfinEnhanced/jellyseerr/*`), reduced to
// the fields Starkfin uses. Everything except ids is optional so new or missing keys never break decoding.

public enum SeerrMediaType: String, Codable, Equatable, Sendable {
    case movie
    case tv
}

/// `GET user-status`. `jellyseerrUserId` is a string on the wire.
public struct SeerrUserStatus: Decodable, Equatable, Sendable {

    public var active: Bool
    public var userFound: Bool?
    public var jellyseerrUserId: String?

    public init(active: Bool, userFound: Bool? = nil, jellyseerrUserId: String? = nil) {
        self.active = active
        self.userFound = userFound
        self.jellyseerrUserId = jellyseerrUserId
    }
}

/// `GET search?query=&page=`.
public struct SeerrSearchPage: Decodable, Equatable, Sendable {

    public var page: Int?
    public var totalPages: Int?
    public var results: [SeerrSearchResult]
}

public struct SeerrSearchResult: Decodable, Equatable, Sendable {

    /// The TMDB id.
    public var id: Int
    /// "movie", "tv" or "person". Kept raw so other types still decode.
    public var mediaType: String
    public var title: String?
    public var name: String?
    public var posterPath: String?
    public var backdropPath: String?
    public var releaseDate: String?
    public var firstAirDate: String?
    public var mediaInfo: SeerrMediaInfo?
    /// TMDB's adult flag (movies only). `nil` when Seerr leaves it out.
    public var adult: Bool?

    public init(
        id: Int,
        mediaType: String,
        title: String? = nil,
        name: String? = nil,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        releaseDate: String? = nil,
        firstAirDate: String? = nil,
        mediaInfo: SeerrMediaInfo? = nil,
        adult: Bool? = nil
    ) {
        self.id = id
        self.mediaType = mediaType
        self.title = title
        self.name = name
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.releaseDate = releaseDate
        self.firstAirDate = firstAirDate
        self.mediaInfo = mediaInfo
        self.adult = adult
    }

    /// `nil` for people and anything else that can't be requested.
    public var type: SeerrMediaType? {
        SeerrMediaType(rawValue: mediaType)
    }

    /// Unique within a page: movies and shows can share a TMDB id.
    public var rowID: String {
        "\(mediaType)-\(id)"
    }

    public var displayTitle: String {
        title ?? name ?? ""
    }
}

/// `mediaInfo` on search results and details, `media` on requests.
public struct SeerrMediaInfo: Decodable, Equatable, Sendable {

    /// `SeerrMediaStatus` raw value.
    public var status: Int?
    public var tmdbId: Int?
    /// The Jellyfin item id, once Seerr has matched the title in the library.
    public var jellyfinMediaId: String?
    public var seasons: [SeerrSeasonStatus]?
    /// Requests for this title. Present on details, often missing elsewhere.
    public var requests: [SeerrMediaRequest]?

    public init(
        status: Int? = nil,
        tmdbId: Int? = nil,
        jellyfinMediaId: String? = nil,
        seasons: [SeerrSeasonStatus]? = nil,
        requests: [SeerrMediaRequest]? = nil
    ) {
        self.status = status
        self.tmdbId = tmdbId
        self.jellyfinMediaId = jellyfinMediaId
        self.seasons = seasons
        self.requests = requests
    }
}

/// A season's status on media (`SeerrMediaStatus`) or on a request (`SeerrRequestStatus`).
public struct SeerrSeasonStatus: Decodable, Equatable, Sendable {

    public var seasonNumber: Int
    public var status: Int?

    public init(seasonNumber: Int, status: Int? = nil) {
        self.seasonNumber = seasonNumber
        self.status = status
    }
}

public struct SeerrUserReference: Decodable, Equatable, Sendable {

    public var id: Int

    public init(id: Int) {
        self.id = id
    }
}

/// One request, from `GET request`, `POST request` or `mediaInfo.requests`.
public struct SeerrMediaRequest: Decodable, Equatable, Sendable, Identifiable {

    public var id: Int
    /// `SeerrRequestStatus` raw value.
    public var status: Int
    /// "movie" or "tv".
    public var type: String?
    /// ISO 8601, e.g. "2026-10-20T18:04:11.000Z".
    public var createdAt: String?
    public var seasons: [SeerrSeasonStatus]?
    public var requestedBy: SeerrUserReference?
    public var media: SeerrMediaInfo?
    public var is4k: Bool?

    public init(
        id: Int,
        status: Int,
        type: String? = nil,
        createdAt: String? = nil,
        seasons: [SeerrSeasonStatus]? = nil,
        requestedBy: SeerrUserReference? = nil,
        media: SeerrMediaInfo? = nil,
        is4k: Bool? = nil
    ) {
        self.id = id
        self.status = status
        self.type = type
        self.createdAt = createdAt
        self.seasons = seasons
        self.requestedBy = requestedBy
        self.media = media
        self.is4k = is4k
    }

    public var mediaType: SeerrMediaType? {
        type.flatMap(SeerrMediaType.init(rawValue:))
    }
}

/// `GET request?take=&skip=&filter=all`.
public struct SeerrRequestPage: Decodable, Equatable, Sendable {

    public var results: [SeerrMediaRequest]
}

public struct SeerrGenre: Decodable, Equatable, Sendable {

    public var id: Int
    public var name: String
}

/// A TMDB season on `tv/{id}`.
public struct SeerrSeason: Decodable, Equatable, Sendable {

    public var seasonNumber: Int
    public var name: String?
    public var episodeCount: Int?

    public init(seasonNumber: Int, name: String? = nil, episodeCount: Int? = nil) {
        self.seasonNumber = seasonNumber
        self.name = name
        self.episodeCount = episodeCount
    }
}

/// `GET movie/{tmdbId}` and `GET tv/{tmdbId}`. Movies fill `title`, `releaseDate` and `runtime`;
/// shows fill `name`, `firstAirDate`, `numberOfSeasons` and `seasons`.
public struct SeerrMediaDetails: Decodable, Equatable, Sendable {

    public var id: Int
    public var title: String?
    public var name: String?
    public var overview: String?
    public var posterPath: String?
    public var backdropPath: String?
    public var releaseDate: String?
    public var firstAirDate: String?
    /// Minutes.
    public var runtime: Int?
    public var numberOfSeasons: Int?
    public var voteAverage: Double?
    public var genres: [SeerrGenre]?
    public var seasons: [SeerrSeason]?
    public var mediaInfo: SeerrMediaInfo?
    /// Movies only: release dates by country, each with its certification.
    public var releases: SeerrReleases?
    /// Series only: one rating per country.
    public var contentRatings: SeerrContentRatings?

    public init(
        id: Int,
        title: String? = nil,
        name: String? = nil,
        overview: String? = nil,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        releaseDate: String? = nil,
        firstAirDate: String? = nil,
        runtime: Int? = nil,
        numberOfSeasons: Int? = nil,
        voteAverage: Double? = nil,
        genres: [SeerrGenre]? = nil,
        seasons: [SeerrSeason]? = nil,
        mediaInfo: SeerrMediaInfo? = nil
    ) {
        self.id = id
        self.title = title
        self.name = name
        self.overview = overview
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.releaseDate = releaseDate
        self.firstAirDate = firstAirDate
        self.runtime = runtime
        self.numberOfSeasons = numberOfSeasons
        self.voteAverage = voteAverage
        self.genres = genres
        self.seasons = seasons
        self.mediaInfo = mediaInfo
    }

    public var displayTitle: String {
        title ?? name ?? ""
    }
}

/// `releases` on `movie/{id}` (TMDB's release dates).
public struct SeerrReleases: Decodable, Equatable, Sendable {

    public var results: [SeerrCountryReleases]?

    public init(results: [SeerrCountryReleases]? = nil) {
        self.results = results
    }
}

public struct SeerrCountryReleases: Decodable, Equatable, Sendable {

    /// ISO 3166-1 code, e.g. "AU".
    public var country: String?
    public var releaseDates: [SeerrReleaseDate]?

    public init(country: String? = nil, releaseDates: [SeerrReleaseDate]? = nil) {
        self.country = country
        self.releaseDates = releaseDates
    }

    private enum CodingKeys: String, CodingKey {
        case country = "iso_3166_1"
        case releaseDates = "release_dates"
    }
}

public struct SeerrReleaseDate: Decodable, Equatable, Sendable {

    /// Often empty.
    public var certification: String?

    public init(certification: String? = nil) {
        self.certification = certification
    }
}

/// `contentRatings` on `tv/{id}`.
public struct SeerrContentRatings: Decodable, Equatable, Sendable {

    public var results: [SeerrContentRating]?

    public init(results: [SeerrContentRating]? = nil) {
        self.results = results
    }
}

public struct SeerrContentRating: Decodable, Equatable, Sendable {

    /// ISO 3166-1 code, e.g. "AU".
    public var country: String?
    public var rating: String?

    public init(country: String? = nil, rating: String? = nil) {
        self.country = country
        self.rating = rating
    }

    private enum CodingKeys: String, CodingKey {
        case country = "iso_3166_1"
        case rating
    }
}

/// Which seasons a TV request asks for: `"all"` or a list.
public enum SeerrRequestSeasons: Equatable, Sendable {
    case all
    case numbers([Int])
}

/// `POST request` body: `{mediaType, mediaId, seasons}`. `seasons` is sent for TV only.
public struct SeerrRequestBody: Encodable, Equatable, Sendable {

    public var mediaType: SeerrMediaType
    public var mediaId: Int
    public var seasons: SeerrRequestSeasons?

    public init(movie tmdbID: Int) {
        self.mediaType = .movie
        self.mediaId = tmdbID
        self.seasons = nil
    }

    public init(tv tmdbID: Int, seasons: SeerrRequestSeasons) {
        self.mediaType = .tv
        self.mediaId = tmdbID
        self.seasons = seasons
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType
        case mediaId
        case seasons
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(mediaId, forKey: .mediaId)

        switch seasons {
        case .all:
            try container.encode("all", forKey: .seasons)
        case let .numbers(numbers):
            try container.encode(numbers, forKey: .seasons)
        case nil:
            break
        }
    }
}

/// One decoder for every Seerr response, in the app and in tests. Dates stay strings.
public enum SeerrJSON {

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
