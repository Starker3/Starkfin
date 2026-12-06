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

struct SeerrModelsTests {

    @Test
    func `decodes user status with a string user id`() throws {
        let status = try SeerrJSON.decode(SeerrUserStatus.self, from: SeerrFixtures.userStatus)
        #expect(status == SeerrUserStatus(active: true, userFound: true, jellyseerrUserId: "1"))

        let inactive = try SeerrJSON.decode(SeerrUserStatus.self, from: SeerrFixtures.userStatusInactive)
        #expect(inactive == SeerrUserStatus(active: false))
    }

    @Test
    func `decodes a search page with movies shows and people`() throws {
        let page = try SeerrJSON.decode(SeerrSearchPage.self, from: SeerrFixtures.search)

        #expect(page.results.count == 4)
        #expect(page.results.map(\.type) == [.movie, .tv, nil, .movie])
        #expect(page.results[0].displayTitle == "Dune")
        #expect(page.results[0].mediaInfo?.status == 2)
        #expect(page.results[1].displayTitle == "Dune: Prophecy")
        #expect(page.results[1].firstAirDate == "2024-11-17")
        #expect(page.results[1].mediaInfo == nil)
        #expect(page.results[1].rowID == "tv-90228")
    }

    @Test
    func `decodes movie details with its requests`() throws {
        let movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)

        #expect(movie.id == 438_631)
        #expect(movie.displayTitle == "Dune")
        #expect(movie.runtime == 155)
        #expect(movie.releaseDate == "2021-09-15")
        #expect(movie.genres?.map(\.name) == ["Science Fiction", "Adventure"])
        #expect(movie.mediaInfo?.status == 2)
        #expect(movie.mediaInfo?.requests?.first?.status == 1)
        #expect(movie.mediaInfo?.requests?.first?.requestedBy == SeerrUserReference(id: 1))
    }

    @Test
    func `decodes tv details with seasons`() throws {
        let show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)

        #expect(show.displayTitle == "Severance")
        #expect(show.numberOfSeasons == 3)
        #expect(show.seasons?.map(\.seasonNumber) == [0, 1, 2, 3])
        #expect(show.mediaInfo?.seasons == [SeerrSeasonStatus(seasonNumber: 1, status: 5)])
        #expect(show.mediaInfo?.jellyfinMediaId == "8a3c5f0e2b6d4e1f9a7b3c5d6e7f8a9b")
        #expect(show.mediaInfo?.requests?.first?.seasons?.map(\.seasonNumber) == [2])
    }

    @Test
    func `decodes the request list`() throws {
        let page = try SeerrJSON.decode(SeerrRequestPage.self, from: SeerrFixtures.requests)

        #expect(page.results.map(\.id) == [53, 52, 50])
        #expect(page.results.map(\.mediaType) == [.movie, .tv, .movie])
        #expect(page.results.map(\.requestedBy?.id) == [1, 4, 1])
        #expect(page.results[0].media?.tmdbId == 438_631)
        #expect(page.results[2].media?.jellyfinMediaId == "0f1e2d3c4b5a69788796a5b4c3d2e1f0")
    }

    @Test
    func `decodes the reply to a new request`() throws {
        let request = try SeerrJSON.decode(SeerrMediaRequest.self, from: SeerrFixtures.createdRequest)

        #expect(request.id == 54)
        #expect(request.status == 1)
        #expect(request.media?.status == 2)
    }

    @Test
    func `encodes request bodies like the web plugin`() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        func json(_ body: SeerrRequestBody) throws -> String {
            try String(decoding: encoder.encode(body), as: UTF8.self)
        }

        #expect(try json(SeerrRequestBody(movie: 438_631)) == #"{"mediaId":438631,"mediaType":"movie"}"#)
        #expect(try json(SeerrRequestBody(tv: 95396, seasons: .all)) == #"{"mediaId":95396,"mediaType":"tv","seasons":"all"}"#)
        #expect(
            try json(SeerrRequestBody(tv: 95396, seasons: .numbers([2, 3])))
                == #"{"mediaId":95396,"mediaType":"tv","seasons":[2,3]}"#
        )
    }
}
