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

struct SeerrRulesTests {

    // MARK: Availability

    @Test
    func `linked active users get their seerr id`() {
        #expect(SeerrAvailability.userID(for: SeerrUserStatus(active: true, userFound: true, jellyseerrUserId: "1")) == 1)
        #expect(SeerrAvailability.userID(for: SeerrUserStatus(active: true, jellyseerrUserId: " 12 ")) == 12)
    }

    @Test
    func `inactive unlinked or malformed hides requests`() {
        #expect(SeerrAvailability.userID(for: SeerrUserStatus(active: false, userFound: true, jellyseerrUserId: "1")) == nil)
        #expect(SeerrAvailability.userID(for: SeerrUserStatus(active: true, userFound: false, jellyseerrUserId: "1")) == nil)
        #expect(SeerrAvailability.userID(for: SeerrUserStatus(active: true, userFound: true, jellyseerrUserId: nil)) == nil)
        #expect(SeerrAvailability.userID(for: SeerrUserStatus(active: true, userFound: true, jellyseerrUserId: "abc")) == nil)
    }

    @Test
    func `an answered status is on or off, never pending`() {
        #expect(SeerrAvailability.outcome(for: SeerrUserStatus(active: true, userFound: true, jellyseerrUserId: "7")) == .on(userID: 7))
        #expect(SeerrAvailability.outcome(for: SeerrUserStatus(active: false, userFound: true, jellyseerrUserId: "7")) == .off)
        #expect(SeerrAvailability.outcome(for: SeerrUserStatus(active: true, userFound: false, jellyseerrUserId: "7")) == .off)
        #expect(SeerrAvailability.outcome(for: SeerrUserStatus(active: true, userFound: true, jellyseerrUserId: nil)) == .off)
    }

    @Test
    func `only a 404 turns a failed check off`() {
        #expect(SeerrAvailability.outcome(failureStatusCode: 404) == .off)
    }

    @Test
    func `a timeout, no network or a cancelled check stays pending`() {
        // No HTTP status: `URLError.timedOut`, `.notConnectedToInternet`, `.cancelled`, `CancellationError`.
        #expect(SeerrAvailability.outcome(failureStatusCode: nil) == .pending)
    }

    @Test
    func `a server error stays pending`() {
        #expect(SeerrAvailability.outcome(failureStatusCode: 500) == .pending)
        #expect(SeerrAvailability.outcome(failureStatusCode: 502) == .pending)
        #expect(SeerrAvailability.outcome(failureStatusCode: 503) == .pending)
    }

    // MARK: My requests

    @Test
    func `keeps only the users requests newest first`() throws {
        let page = try SeerrJSON.decode(SeerrRequestPage.self, from: SeerrFixtures.requests)

        #expect(MyRequests.filter(page.results, userID: 1).map(\.id) == [53, 50])
        #expect(MyRequests.filter(page.results, userID: 4).map(\.id) == [52])
        #expect(MyRequests.filter(page.results, userID: 99).isEmpty)
    }

    @Test
    func `sorts by date and keeps undated requests last`() {
        let me = SeerrUserReference(id: 1)
        let requests = [
            SeerrMediaRequest(id: 1, status: 1, createdAt: nil, requestedBy: me),
            SeerrMediaRequest(id: 2, status: 1, createdAt: "2026-10-01T00:00:00.000Z", requestedBy: me),
            SeerrMediaRequest(id: 3, status: 1, createdAt: "2026-10-05T00:00:00.000Z", requestedBy: me),
            SeerrMediaRequest(id: 4, status: 1, createdAt: nil, requestedBy: me),
            SeerrMediaRequest(id: 5, status: 1, createdAt: "2026-10-05T00:00:00.000Z", requestedBy: nil),
        ]

        #expect(MyRequests.filter(requests, userID: 1).map(\.id) == [3, 2, 1, 4])
    }

    // MARK: Search

    @Test
    func `search row keeps requestable movies and shows`() throws {
        let page = try SeerrJSON.decode(SeerrSearchPage.self, from: SeerrFixtures.search)

        // The person and the available 1984 Dune are dropped.
        #expect(SeerrSearchFilter.notInLibrary(page.results).map(\.rowID) == ["movie-438631", "tv-90228"])
    }

    @Test
    func `search row drops repeats`() {
        let dune = SeerrSearchResult(id: 438_631, mediaType: "movie", title: "Dune")
        let show = SeerrSearchResult(id: 438_631, mediaType: "tv", name: "Same id")

        #expect(SeerrSearchFilter.notInLibrary([dune, show, dune]).map(\.rowID) == ["movie-438631", "tv-438631"])
    }

    @Test
    func `not in library drops adult titles`() {
        let adult = SeerrSearchResult(id: 1, mediaType: "movie", title: "A", adult: true)
        let other = SeerrSearchResult(id: 2, mediaType: "movie", title: "B", adult: false)

        #expect(SeerrSearchFilter.notInLibrary([adult, other]).map(\.rowID) == ["movie-2"])
    }

    // MARK: Request button

    @Test
    func `movie options`() throws {
        let pending = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)
        #expect(SeerrRequestRules.options(mediaType: .movie, details: pending) == SeerrRequestOptions(
            badge: .pendingApproval,
            canRequest: false
        ))

        var fresh = pending
        fresh.mediaInfo = nil
        #expect(SeerrRequestRules.options(mediaType: .movie, details: fresh) == SeerrRequestOptions(badge: nil, canRequest: true))

        fresh.mediaInfo = SeerrMediaInfo(status: 7)
        #expect(SeerrRequestRules.options(mediaType: .movie, details: fresh).canRequest)

        fresh.mediaInfo = SeerrMediaInfo(status: 6)
        #expect(SeerrRequestRules.options(mediaType: .movie, details: fresh) == SeerrRequestOptions(badge: nil, canRequest: false))
    }

    @Test
    func `failed movie requests block a new one`() throws {
        // Seerr rejects a movie request as a duplicate while any request is neither declined nor
        // completed, so a failed one blocks it. Retrying needs MANAGE_REQUESTS, which we don't use.
        var movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)
        movie.mediaInfo?.status = 3
        movie.mediaInfo?.requests?[0].status = 4

        // The badge still says it failed.
        #expect(SeerrRequestRules.options(mediaType: .movie, details: movie) == SeerrRequestOptions(
            badge: .failed,
            canRequest: false
        ))

        // Even with no title badge (media deleted), the failed request still blocks, and it
        // supplies the badge so the page never shows neither a status nor a button.
        movie.mediaInfo?.status = 7
        #expect(SeerrRequestRules.options(mediaType: .movie, details: movie) == SeerrRequestOptions(
            badge: .failed,
            canRequest: false
        ))

        // Same for a pending request on a title Seerr still lists as unknown.
        movie.mediaInfo?.status = 1
        movie.mediaInfo?.requests?[0].status = 1
        #expect(SeerrRequestRules.options(mediaType: .movie, details: movie) == SeerrRequestOptions(
            badge: .pendingApproval,
            canRequest: false
        ))
    }

    @Test
    func `4K requests do not cover this client's non-4K request`() throws {
        var movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)
        movie.mediaInfo?.status = 1
        movie.mediaInfo?.requests?[0].status = 2
        movie.mediaInfo?.requests?[0].is4k = true

        #expect(SeerrRequestRules.options(mediaType: .movie, details: movie) == SeerrRequestOptions(
            badge: nil,
            canRequest: true
        ))

        movie.mediaInfo?.requests?[0].is4k = false
        #expect(!SeerrRequestRules.options(mediaType: .movie, details: movie).canRequest)

        let decoded = try SeerrJSON.decode(SeerrMediaRequest.self, from: Data(#"{"id":1,"status":2,"is4k":true}"#.utf8))
        #expect(decoded.is4k == true)
    }

    @Test
    func `declined or completed movie requests do not block`() throws {
        var movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)

        // Completed, then the file was deleted: it can be asked for again.
        movie.mediaInfo?.status = 7
        movie.mediaInfo?.requests?[0].status = 5
        #expect(SeerrRequestRules.options(mediaType: .movie, details: movie) == SeerrRequestOptions(
            badge: nil,
            canRequest: true
        ))

        // Declined: open again.
        movie.mediaInfo?.status = 1
        movie.mediaInfo?.requests?[0].status = 3
        #expect(SeerrRequestRules.options(mediaType: .movie, details: movie).canRequest)

        // A live request beside them blocks.
        movie.mediaInfo?.requests?.append(SeerrMediaRequest(id: 32, status: 2))
        #expect(!SeerrRequestRules.options(mediaType: .movie, details: movie).canRequest)
    }

    @Test
    func `tv offers only open seasons`() throws {
        let show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)

        // Season 0 is specials, 1 is available, 2 is requested: only 3 is open.
        #expect(SeerrRequestRules.options(mediaType: .tv, details: show) == SeerrRequestOptions(
            badge: .partiallyAvailable,
            canRequest: true,
            requestableSeasons: [3]
        ))
        #expect(SeerrRequestRules.seasonChoices(requestableSeasons: [3]) == [.all, .season(3)])
    }

    @Test
    func `a tv title with no status of its own shows its open request`() throws {
        // NER-832 (Foundation): seasons 1 and 2 left the library, season 3 was requested and approved.
        // The title is Deleted, so it has no badge; the page showed only "+ Request".
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.status = 7
        show.mediaInfo?.seasons = [
            SeerrSeasonStatus(seasonNumber: 1, status: 7),
            SeerrSeasonStatus(seasonNumber: 2, status: 7),
            SeerrSeasonStatus(seasonNumber: 3, status: 1),
        ]
        show.mediaInfo?.requests = [
            SeerrMediaRequest(id: 418, status: 5, seasons: [SeerrSeasonStatus(seasonNumber: 1)]),
            SeerrMediaRequest(id: 1941, status: 2, seasons: [SeerrSeasonStatus(seasonNumber: 3)]),
        ]

        #expect(SeerrRequestRules.options(mediaType: .tv, details: show) == SeerrRequestOptions(
            badge: .approved,
            canRequest: true,
            requestableSeasons: [1, 2]
        ))

        // The title's own badge still wins.
        show.mediaInfo?.status = 3
        #expect(SeerrRequestRules.options(mediaType: .tv, details: show).badge == .processing)
    }

    @Test
    func `after one season is requested the rest stay requestable beside its status`() throws {
        // NER-868 L2: the request page re-reads a show after a request; Season 1 of three was asked for.
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo = SeerrMediaInfo(
            status: 2,
            seasons: [SeerrSeasonStatus(seasonNumber: 1, status: 2)],
            requests: [SeerrMediaRequest(id: 70, status: 1, seasons: [SeerrSeasonStatus(seasonNumber: 1)])]
        )

        #expect(SeerrRequestRules.options(mediaType: .tv, details: show) == SeerrRequestOptions(
            badge: .pendingApproval,
            canRequest: true,
            requestableSeasons: [2, 3]
        ))
    }

    @Test
    func `declined season requests can be asked for again`() throws {
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.requests?[0].status = 3

        #expect(SeerrRequestRules.requestableSeasons(details: show) == [2, 3])
    }

    @Test
    func `failed season requests still cover their seasons`() throws {
        // Fixture: season 1 available, season 2 covered only by request 52. Request 52 failed:
        // Seerr still counts season 2 as requested (only declined and completed are skipped).
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.requests?[0].status = 4

        #expect(SeerrRequestRules.requestableSeasons(details: show) == [3])
    }

    @Test
    func `completed season requests do not cover their seasons`() throws {
        // Completed, then removed from the library (no season status): open again, as in Seerr.
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.requests?[0].status = 5

        #expect(SeerrRequestRules.requestableSeasons(details: show) == [2, 3])
    }

    @Test
    func `seasons left processing by a failed request stay taken`() throws {
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.requests?[0].status = 4
        show.mediaInfo?.seasons?.append(SeerrSeasonStatus(seasonNumber: 2, status: 3))

        #expect(SeerrRequestRules.requestableSeasons(details: show) == [3])
        #expect(SeerrRequestRules.options(mediaType: .tv, details: show).canRequest)
        // "All Seasons" names the open seasons, not "all" (seasons 1 and 2 are taken).
        #expect(SeerrRequestRules.body(mediaType: .tv, details: show, choice: .all) == SeerrRequestBody(
            tv: 95396,
            seasons: .numbers([3])
        ))

        // Pending with only a failed request: taken too.
        show.mediaInfo?.seasons?[1].status = 2
        #expect(SeerrRequestRules.requestableSeasons(details: show) == [3])
    }

    @Test
    func `seasons stay taken while a request or the library covers them`() throws {
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.seasons?.append(SeerrSeasonStatus(seasonNumber: 2, status: 3))
        show.mediaInfo?.requests?.append(SeerrMediaRequest(
            id: 60,
            status: 4,
            seasons: [SeerrSeasonStatus(seasonNumber: 2), SeerrSeasonStatus(seasonNumber: 1)]
        ))

        // Request 52 (approved) and failed request 60 cover season 2; season 1 is available.
        #expect(SeerrRequestRules.requestableSeasons(details: show) == [3])

        // Processing with no request listed stays taken.
        show.mediaInfo?.requests = []
        #expect(SeerrRequestRules.requestableSeasons(details: show) == [3])

        // A failed request covers seasons 2 and 3; season 3 is also partially available.
        show.mediaInfo?.requests = [SeerrMediaRequest(
            id: 61,
            status: 4,
            seasons: [SeerrSeasonStatus(seasonNumber: 2), SeerrSeasonStatus(seasonNumber: 3)]
        )]
        show.mediaInfo?.seasons?.append(SeerrSeasonStatus(seasonNumber: 3, status: 4))
        #expect(SeerrRequestRules.requestableSeasons(details: show).isEmpty)
        #expect(!SeerrRequestRules.options(mediaType: .tv, details: show).canRequest)
    }

    @Test
    func `fully covered shows cannot be requested`() throws {
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo?.status = 5
        show.mediaInfo?.seasons = [1, 2, 3].map { SeerrSeasonStatus(seasonNumber: $0, status: 5) }

        #expect(SeerrRequestRules.options(mediaType: .tv, details: show) == SeerrRequestOptions(
            badge: .available,
            canRequest: false,
            requestableSeasons: []
        ))
        #expect(SeerrRequestRules.seasonChoices(requestableSeasons: []).isEmpty)
    }

    @Test
    func `a show with no regular seasons says why there is no request button`() throws {
        // NER-868 L3: newly announced, or specials only on TMDB.
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        show.mediaInfo = nil
        show.seasons = [SeerrSeason(seasonNumber: 0)]
        #expect(!SeerrRequestRules.options(mediaType: .tv, details: show).canRequest)
        #expect(SeerrRequestRules.note(mediaType: .tv, details: show) == SeerrRequestRules.noSeasonsNote)

        show.seasons = nil
        #expect(SeerrRequestRules.note(mediaType: .tv, details: show) == SeerrRequestRules.noSeasonsNote)

        // A status explains itself; a blocklisted title stays silent.
        show.mediaInfo = SeerrMediaInfo(status: 3)
        #expect(SeerrRequestRules.note(mediaType: .tv, details: show) == nil)
        show.mediaInfo = SeerrMediaInfo(status: 6)
        #expect(SeerrRequestRules.note(mediaType: .tv, details: show) == nil)
    }

    @Test
    func `shows with seasons and movies get no note`() throws {
        let show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        #expect(SeerrRequestRules.note(mediaType: .tv, details: show) == nil)

        var fullyCovered = show
        fullyCovered.mediaInfo?.status = 5
        fullyCovered.mediaInfo?.seasons = [1, 2, 3].map { SeerrSeasonStatus(seasonNumber: $0, status: 5) }
        #expect(SeerrRequestRules.note(mediaType: .tv, details: fullyCovered) == nil)

        var movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)
        movie.mediaInfo = nil
        #expect(SeerrRequestRules.note(mediaType: .movie, details: movie) == nil)
    }

    @Test
    func `request bodies`() throws {
        let movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)
        #expect(SeerrRequestRules.body(mediaType: .movie, details: movie) == SeerrRequestBody(movie: 438_631))

        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        #expect(SeerrRequestRules.body(mediaType: .tv, details: show, choice: .season(3)) == SeerrRequestBody(
            tv: 95396,
            seasons: .numbers([3])
        ))
        // Seasons 1 and 2 are taken, so "All Seasons" names the open one.
        #expect(SeerrRequestRules.body(mediaType: .tv, details: show, choice: .all) == SeerrRequestBody(
            tv: 95396,
            seasons: .numbers([3])
        ))

        show.mediaInfo = nil
        #expect(SeerrRequestRules.body(mediaType: .tv, details: show, choice: .all) == SeerrRequestBody(tv: 95396, seasons: .all))
    }

    @Test
    func `season choice titles`() {
        #expect(SeerrSeasonChoice.all.title == "All Seasons")
        #expect(SeerrSeasonChoice.season(2).title == "Season 2")
    }

    // MARK: Library match

    @Test
    func `finds the jellyfin item by tmdb id`() {
        let items: [[String: String]?] = [
            nil,
            ["Imdb": "tt1160419"],
            ["Tmdb": "841"],
            ["Imdb": "tt1160419", "Tmdb": "438631"],
        ]

        #expect(TMDBLibraryMatch.firstIndex(in: items, tmdbID: 438_631) == 3)
        #expect(TMDBLibraryMatch.firstIndex(in: [["tmdb": "438631"]], tmdbID: 438_631) == 0)
        #expect(TMDBLibraryMatch.firstIndex(in: items, tmdbID: 1) == nil)
    }

    @Test
    func `a library item's TMDB id comes from its provider ids`() {
        #expect(TMDBLibraryMatch.tmdbID(in: ["Imdb": "tt1", "Tmdb": " 60625 "]) == 60625)
        #expect(TMDBLibraryMatch.tmdbID(in: ["tmdb": "60625"]) == 60625)
        #expect(TMDBLibraryMatch.tmdbID(in: ["Tvdb": "275274"]) == nil)
        #expect(TMDBLibraryMatch.tmdbID(in: ["Tmdb": "n/a"]) == nil)
        #expect(TMDBLibraryMatch.tmdbID(in: nil) == nil)
    }

    // MARK: Errors

    @Test
    func `load error messages are plain sentences`() {
        #expect(SeerrErrorMessage.load == "Requests aren't available right now. Try again later.")
        #expect(SeerrErrorMessage.loadTitle == "Couldn't load this title. Try again later.")
    }

    @Test
    func `request error messages`() {
        #expect(SeerrErrorMessage.request(statusCode: 403) == "You don't have permission to request this.")
        #expect(SeerrErrorMessage.request(statusCode: 409) == "This has already been requested.")
        #expect(SeerrErrorMessage.alreadyRequested == "This has already been requested.")
        #expect(SeerrErrorMessage.request(statusCode: 400) == "Couldn't send the request (error 400).")
        #expect(SeerrErrorMessage.request(statusCode: 500) == "Requests aren't available right now. Try again later.")
        #expect(SeerrErrorMessage.request(statusCode: nil) == "Requests aren't available right now. Try again later.")
    }
}
