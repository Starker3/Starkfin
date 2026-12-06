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

/// Seasons Seerr lists that the Jellyfin series doesn't have (iOS part 3 spec §4b, R11). The fixture is Severance:
/// Specials and Seasons 1–3; Season 1 available; request 52 (approved, user 4) names Season 2.
struct SeerrMissingSeasonsTests {

    private func severance() throws -> SeerrMediaDetails {
        try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
    }

    // MARK: Which seasons are missing

    @Test
    func `seasons Seerr lists that Jellyfin lacks are missing, in order, with their state`() throws {
        #expect(try SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: severance()) == [
            SeerrMissingSeason(number: 2, badge: .approved, canRequest: false),
            SeerrMissingSeason(number: 3, badge: nil, canRequest: true),
        ])
    }

    @Test
    func `specials never count, and a series with every season has none missing`() throws {
        #expect(try SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [], details: severance()) == [
            SeerrMissingSeason(number: 1, badge: .available, canRequest: false),
            SeerrMissingSeason(number: 2, badge: .approved, canRequest: false),
            SeerrMissingSeason(number: 3, badge: nil, canRequest: true),
        ])
        #expect(try SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [0, 1, 2, 3], details: severance()).isEmpty)
        #expect(try SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1, 2, 3], details: severance()).isEmpty)
    }

    @Test
    func `jellyfin seasons count in any order, and unnumbered ones match nothing`() throws {
        #expect(try SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [nil, 3, 1], details: severance()).map(\.number) == [2])
    }

    @Test
    func `a show with no regular seasons has none missing`() throws {
        var show = try severance()
        show.seasons = [SeerrSeason(seasonNumber: 0, name: "Specials", episodeCount: 2)]

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [], details: show).isEmpty)
    }

    // MARK: Each missing season's state

    @Test
    func `a pending request reads Pending approval and blocks a new one`() throws {
        var show = try severance()
        show.mediaInfo?.requests?[0].status = 1

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: .pendingApproval, canRequest: false))
    }

    @Test
    func `an approved request on a downloading season reads Processing`() throws {
        var show = try severance()
        show.mediaInfo?.seasons?.append(SeerrSeasonStatus(seasonNumber: 2, status: 3))

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: .processing, canRequest: false))
    }

    @Test
    func `a failed request reads Failed and still blocks`() throws {
        var show = try severance()
        show.mediaInfo?.requests?[0].status = 4

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: .failed, canRequest: false))
    }

    @Test
    func `a declined request reads Declined and the season can be asked for again`() throws {
        // Plan ruling P5: the badge and Request Season 2 together.
        var show = try severance()
        show.mediaInfo?.requests?[0].status = 3

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: .declined, canRequest: true))
    }

    @Test
    func `a season waiting for approval with no request listed reads Pending approval`() throws {
        var show = try severance()
        show.mediaInfo?.requests = []
        show.mediaInfo?.seasons?.append(SeerrSeasonStatus(seasonNumber: 2, status: 2))

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: .pendingApproval, canRequest: false))
    }

    @Test
    func `4K requests do not count for this client's non-4K requests`() throws {
        var show = try severance()
        show.mediaInfo?.requests?[0].is4k = true

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: nil, canRequest: true))
    }

    @Test
    func `a blocklisted show lists its missing seasons with nothing to offer`() throws {
        var show = try severance()
        show.mediaInfo?.status = 6

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show) == [
            SeerrMissingSeason(number: 2, badge: nil, canRequest: false),
            SeerrMissingSeason(number: 3, badge: nil, canRequest: false),
        ])
    }

    @Test
    func `a show Seerr knows nothing about can have every missing season requested`() throws {
        var show = try severance()
        show.mediaInfo = nil

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show) == [
            SeerrMissingSeason(number: 2, badge: nil, canRequest: true),
            SeerrMissingSeason(number: 3, badge: nil, canRequest: true),
        ])
    }

    @Test
    func `an unaired season with no episodes is missing and can be requested`() throws {
        // Plan ruling P6.
        var show = try severance()
        show.seasons?.append(SeerrSeason(seasonNumber: 4, name: "Season 4", episodeCount: 0))

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1, 2, 3], details: show) == [
            SeerrMissingSeason(number: 4, badge: nil, canRequest: true),
        ])
    }

    @Test
    func `a declined request beside an active one shows the active one and blocks`() throws {
        var show = try severance()
        show.mediaInfo?.requests?[0].status = 3
        show.mediaInfo?.requests?.append(SeerrMediaRequest(
            id: 99,
            status: 1,
            seasons: [SeerrSeasonStatus(seasonNumber: 2, status: 1)]
        ))

        #expect(SeerrMissingSeasons.missing(jellyfinSeasonNumbers: [1], details: show).first ==
            SeerrMissingSeason(number: 2, badge: .pendingApproval, canRequest: false))
    }

    // MARK: Words

    @Test
    func `a missing season's words`() {
        let open = SeerrMissingSeason(number: 3, badge: nil, canRequest: true)
        let pending = SeerrMissingSeason(number: 2, badge: .pendingApproval, canRequest: false)

        #expect(open.id == 3)
        #expect(open.title == "Season 3")
        #expect(open.note == "Season 3 isn't on the server.")
        #expect(open.requestTitle == "Request Season 3")
        #expect(open.accessibilityLabel == "Season 3, not on the server")
        #expect(pending.accessibilityLabel == "Season 2, not on the server, Pending approval")
    }

    // MARK: The season picker

    @Test
    func `missing seasons sit among the jellyfin seasons in number order`() {
        #expect(SeerrMissingSeasons.pickerSlots(jellyfinSeasonNumbers: [1], missing: [2, 3]) == [
            .jellyfin(index: 0), .missing(seasonNumber: 2), .missing(seasonNumber: 3),
        ])
        #expect(SeerrMissingSeasons.pickerSlots(jellyfinSeasonNumbers: [1, 3], missing: [4, 2]) == [
            .jellyfin(index: 0), .missing(seasonNumber: 2), .jellyfin(index: 1), .missing(seasonNumber: 4),
        ])
    }

    @Test
    func `specials and unnumbered seasons keep their place`() {
        #expect(SeerrMissingSeasons.pickerSlots(jellyfinSeasonNumbers: [0, 2], missing: [1, 3]) == [
            .jellyfin(index: 0), .missing(seasonNumber: 1), .jellyfin(index: 1), .missing(seasonNumber: 3),
        ])
        #expect(SeerrMissingSeasons.pickerSlots(jellyfinSeasonNumbers: [nil, 2], missing: [1]) == [
            .jellyfin(index: 0), .missing(seasonNumber: 1), .jellyfin(index: 1),
        ])
    }

    @Test
    func `with nothing missing the picker is the jellyfin seasons, and with no jellyfin seasons the missing ones`() {
        #expect(SeerrMissingSeasons.pickerSlots(jellyfinSeasonNumbers: [1, 2], missing: []) == [
            .jellyfin(index: 0), .jellyfin(index: 1),
        ])
        #expect(SeerrMissingSeasons.pickerSlots(jellyfinSeasonNumbers: [], missing: [1, 2]) == [
            .missing(seasonNumber: 1), .missing(seasonNumber: 2),
        ])
    }
}
