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

/// Step B (iOS part 4): the household's TVs through Homestead's household remote, with step A as the fallback.
struct CompanionHouseholdTests {

    private let now = CompanionFixtures.now
    private let viewer = CompanionViewer(userID: "user-1", deviceID: "iOS_phone")

    @Test
    func `Homestead is asked until it says no`() {
        #expect(CompanionHouseholdRules.asksHomestead(.unknown, now: now))
        #expect(CompanionHouseholdRules.asksHomestead(.available, now: now))
    }

    @Test
    func `after a no it's asked again ten minutes later`() {
        #expect(CompanionHouseholdRules.askAgainAfter == 600)
        #expect(!CompanionHouseholdRules.asksHomestead(.unavailable(since: now), now: now.addingTimeInterval(599)))
        #expect(CompanionHouseholdRules.asksHomestead(.unavailable(since: now), now: now.addingTimeInterval(600)))
    }

    @Test
    func `no Homestead or an older one (404) falls back to Jellyfin's list`() {
        let after = CompanionHouseholdRules.afterFailure(status: 404, was: .unknown, now: now)

        #expect(after.availability == .unavailable(since: now))
        #expect(after.fallsBack)
    }

    @Test
    func `a profile that isn't a household's main account (403) falls back too`() {
        let after = CompanionHouseholdRules.afterFailure(status: 403, was: .available, now: now)

        #expect(after.availability == .unavailable(since: now))
        #expect(after.fallsBack)
    }

    @Test
    func `a Homestead that can't read its own settings (400) falls back too`() {
        // `HouseholdRemoteController` answers 400 "Plugin configuration missing." to the list read; the phone still
        // lists its own TVs (step B final review).
        let after = CompanionHouseholdRules.afterFailure(status: 400, was: .available, now: now)

        #expect(after.availability == .unavailable(since: now))
        #expect(after.fallsBack)
    }

    @Test
    func `no answer, a sign-in problem, a rate limit or a server error is a failed read`() {
        for status in [nil, 401, 429, 500, 503] as [Int?] {
            let after = CompanionHouseholdRules.afterFailure(status: status, was: .available, now: now)

            #expect(after.availability == .available)
            #expect(!after.fallsBack)
        }
    }

    @Test
    func `the household is whoever Homestead listed`() {
        let sessions = [
            CompanionFixtures.session(id: "own", userID: "user-1"),
            CompanionFixtures.session(id: "kids", deviceID: "tvOS_bedroom", userID: "kids"),
            CompanionFixtures.session(id: "nobody", deviceID: "tizen_hall", userID: nil),
        ]
        let household = CompanionHouseholdRules.viewer(viewer, householdSessions: sessions)

        #expect(household.userID == "user-1")
        #expect(household.deviceID == "iOS_phone")
        #expect(household.householdUserIDs == ["kids"])
    }

    @Test
    func `a household profile's TV is listed only from Homestead's list`() {
        let kidsTV = CompanionFixtures.session(id: "kids-tv", deviceID: "tvOS_bedroom", deviceName: "Bedroom", userID: "kids")
        let household = CompanionHouseholdRules.viewer(viewer, householdSessions: [kidsTV])

        #expect(CompanionTargets.targets(from: [kidsTV], viewer: household, now: now).map(\.id) == ["kids-tv"])
        #expect(CompanionTargets.targets(from: [kidsTV], viewer: viewer, now: now).isEmpty)
    }

    @Test
    func `this profile's TVs keep Jellyfin's calls and the household's go through Homestead`() {
        #expect(CompanionHouseholdRules.route(for: CompanionFixtures.session(userID: "user-1"), viewer: viewer) == .jellyfin)
        #expect(CompanionHouseholdRules.route(for: CompanionFixtures.session(userID: "kids"), viewer: viewer) == .homestead)
    }

    @Test
    func `ids in another format or case are still the same profile`() {
        let own = CompanionViewer(userID: "ABCDEF01-2345-6789-ABCD-EF0123456789", deviceID: "iOS_phone")
        let sessions = [
            CompanionFixtures.session(id: "own", userID: "abcdef0123456789abcdef0123456789"),
            CompanionFixtures.session(id: "kids", deviceID: "tvOS_bedroom", userID: "kids"),
        ]

        #expect(CompanionHouseholdRules.viewer(own, householdSessions: sessions).householdUserIDs == ["kids"])
        #expect(CompanionHouseholdRules.route(for: sessions[0], viewer: own) == .jellyfin)
        #expect(CompanionHouseholdRules.route(for: sessions[1], viewer: own) == .homestead)
    }

    @Test
    func `a non-fallback failure keeps what was known`() {
        let since = now.addingTimeInterval(-100)

        for was in [CompanionHouseholdAvailability.unknown, .unavailable(since: since)] {
            let after = CompanionHouseholdRules.afterFailure(status: 500, was: was, now: now)

            #expect(after.availability == was)
            #expect(!after.fallsBack)
        }
    }

    @Test
    func `a session with no owner never goes through Homestead`() {
        #expect(CompanionHouseholdRules.route(for: CompanionFixtures.session(userID: nil), viewer: viewer) == .jellyfin)
    }

    @Test
    func `a no from the future (clock moved back) is asked again`() {
        #expect(CompanionHouseholdRules.asksHomestead(.unavailable(since: now.addingTimeInterval(60)), now: now))
    }

    @Test
    func `the household's words`() {
        #expect(CompanionCopy.noHouseholdTVs == "No TVs found. Open Starkfin on the TV, signed in to this household.")
        #expect(CompanionCopy.profileCantPlay(name: "Bedroom") == "Bedroom's profile can't play that")
    }
}
