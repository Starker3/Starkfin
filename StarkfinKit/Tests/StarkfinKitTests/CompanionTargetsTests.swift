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

/// The TVs the phone lists (iOS part 4 spec §1): remote control (its socket connected), video, not this device, active
/// in the last 12 hours, the same profile (step B adds the household's); one row per device, Starkfin's apps first.
struct CompanionTargetsTests {

    private let viewer = CompanionViewer(userID: "user-1", deviceID: "iOS_phone")

    private func targets(_ sessions: [CompanionSession], viewer: CompanionViewer? = nil) -> [CompanionSession] {
        CompanionTargets.targets(from: sessions, viewer: viewer ?? self.viewer, now: CompanionFixtures.now)
    }

    @Test
    func `a TV of the same profile that can play video is listed`() {
        #expect(targets([CompanionFixtures.session()]).map(\.id) == ["session-1"])
    }

    @Test
    func `a session without remote control isn't listed`() {
        #expect(targets([CompanionFixtures.session(supportsMediaControl: false)]).isEmpty)
    }

    @Test
    func `a session that can't play video isn't listed`() {
        #expect(targets([CompanionFixtures.session(playableMediaTypes: ["Audio"])]).isEmpty)
        #expect(targets([CompanionFixtures.session(playableMediaTypes: [])]).isEmpty)
    }

    @Test
    func `this device isn't listed`() {
        #expect(targets([CompanionFixtures.session(deviceID: "iOS_phone", client: "Starkfin iOS")]).isEmpty)
    }

    @Test
    func `a TV idle on its Home is listed for 12 hours`() {
        // Jellyfin's last activity stands still while a TV app idles, though its socket stays connected (Task 5 QA: a
        // TV left 10 minutes on its Home dropped out). The bound only guards against ghost sessions.
        #expect(CompanionTargets.activeWithinSeconds == 43200)
        #expect(targets([CompanionFixtures.session(secondsAgo: 601)]).count == 1)
        #expect(targets([CompanionFixtures.session(secondsAgo: 3 * 3600)]).count == 1)
        #expect(targets([CompanionFixtures.session(secondsAgo: 43200)]).count == 1)
        #expect(targets([CompanionFixtures.session(secondsAgo: 43201)]).isEmpty)
    }

    @Test
    func `a session with no last activity isn't listed`() {
        #expect(targets([CompanionFixtures.session(secondsAgo: nil)]).isEmpty)
    }

    @Test
    func `another profile's TV isn't listed in step A`() {
        #expect(targets([CompanionFixtures.session(userID: "user-2")]).isEmpty)
        #expect(targets([CompanionFixtures.session(userID: nil)]).isEmpty)
    }

    @Test
    func `step B's household profiles are listed when passed`() {
        let household = CompanionViewer(userID: "user-1", deviceID: "iOS_phone", householdUserIDs: ["user-2"])
        let sessions = [
            CompanionFixtures.session(id: "kids", deviceID: "tvOS_bedroom", deviceName: "Bedroom", userID: "user-2"),
            CompanionFixtures.session(id: "other", deviceID: "tvOS_den", deviceName: "Den", userID: "user-3"),
        ]

        #expect(targets(sessions, viewer: household).map(\.id) == ["kids"])
    }

    @Test
    func `ids match whether dashed or not, in either case`() {
        // Jellyfin's list and Homestead's may write the same Guid differently (step B).
        let dashed = "1A2B3C4D-0000-4000-8000-00000000AB12"
        let plain = "1a2b3c4d00004000800000000000ab12"
        let kidsDashed = "9F8E7D6C-0000-4000-8000-00000000CD34"
        let kidsPlain = "9f8e7d6c00004000800000000000cd34"

        let own = CompanionViewer(userID: dashed, deviceID: "iOS_phone")
        #expect(targets([CompanionFixtures.session(userID: plain)], viewer: own).count == 1)
        #expect(targets([CompanionFixtures.session(userID: plain.uppercased())], viewer: own).count == 1)

        let household = CompanionViewer(userID: plain, deviceID: "iOS_phone", householdUserIDs: [kidsDashed])
        let sessions = [
            CompanionFixtures.session(id: "mine", deviceID: "tvOS_livingroom", deviceName: "Living Room", userID: dashed),
            CompanionFixtures.session(id: "kids", deviceID: "tvOS_bedroom", deviceName: "Bedroom", userID: kidsPlain),
            CompanionFixtures.session(id: "other", deviceID: "tvOS_den", deviceName: "Den", userID: "00000000000040008000000000000001"),
        ]
        #expect(Set(targets(sessions, viewer: household).map(\.id)) == ["mine", "kids"])
    }

    @Test
    func `a household list read through the household viewer keeps mixed formats`() {
        // The viewer Homestead's list builds (`CompanionHouseholdRules.viewer`) and the filter agree on every format.
        let base = CompanionViewer(userID: "1A2B3C4D-0000-4000-8000-00000000AB12", deviceID: "iOS_phone")
        let sessions = [
            CompanionFixtures.session(
                id: "mine",
                deviceID: "tvOS_livingroom",
                deviceName: "Living Room",
                userID: "1a2b3c4d00004000800000000000ab12"
            ),
            CompanionFixtures.session(
                id: "kids",
                deviceID: "tvOS_bedroom",
                deviceName: "Bedroom",
                userID: "9f8e7d6c00004000800000000000cd34"
            ),
        ]
        let household = CompanionHouseholdRules.viewer(base, householdSessions: sessions)

        #expect(Set(targets(sessions, viewer: household).map(\.id)) == ["mine", "kids"])
        #expect(CompanionHouseholdRules.route(for: sessions[0], viewer: household) == .jellyfin)
        #expect(CompanionHouseholdRules.route(for: sessions[1], viewer: household) == .homestead)
    }

    @Test
    func `a device is listed once, with its latest session`() {
        let sessions = [
            CompanionFixtures.session(id: "old", secondsAgo: 300),
            CompanionFixtures.session(id: "new", secondsAgo: 5),
        ]

        #expect(targets(sessions).map(\.id) == ["new"])
    }

    @Test
    func `Starkfin's apps come first, then by name`() {
        let sessions = [
            CompanionFixtures.session(id: "web", deviceID: "web_1", deviceName: "Attic", client: "Jellyfin Web"),
            CompanionFixtures.session(id: "livingroom", deviceID: "tvOS_livingroom", deviceName: "Living Room", client: "Starkfin tvOS"),
            CompanionFixtures.session(id: "bedroom", deviceID: "tizen_1", deviceName: "Bedroom TV", client: "Starkfin Tizen"),
        ]

        #expect(targets(sessions).map(\.id) == ["livingroom", "bedroom", "web"])
    }

    @Test
    func `the TV's kind comes from the app`() {
        func kind(_ client: String, _ deviceName: String = "Living Room") -> String {
            CompanionTargets.name(of: CompanionFixtures.session(deviceName: deviceName, client: client))
        }

        #expect(kind("Starkfin tvOS") == "Apple TV")
        #expect(kind("Starkfin Tizen", "Bedroom TV") == "Samsung TV")
        #expect(kind("Starkfin webOS", "LG OLED") == "LG TV")
        #expect(kind("Starkfin iOS", "Alex's iPhone") == "iPhone")
        #expect(kind("Starkfin iPadOS", "Alex's iPad") == "iPad")
        #expect(kind("Jellyfin Web", "Attic") == "Attic")
        #expect(kind("Starkfin Web", "Study") == "Study")
        #expect(kind("Jellyfin Web", "  ") == "TV")
    }

    @Test
    func `the profile comes from the household list, else the phone's own profile`() {
        let profiles = CompanionProfileNames(
            household: ["a1b2c3d4-0000-0000-0000-000000000001": "Kids"],
            ownUserID: "user-1",
            ownName: "Alex"
        )

        // Household hit, ids written dashed or not, in either case.
        #expect(profiles.name(forUserID: "A1B2C3D4000000000000000000000001") == "Kids")
        // The phone's own user, not in the list.
        #expect(profiles.name(forUserID: "user-1") == "Alex")
        // Unknown.
        #expect(profiles.name(forUserID: "stranger") == nil)
        #expect(profiles.name(forUserID: nil) == nil)
        #expect(CompanionProfileNames.none.name(forUserID: "user-1") == nil)
        // The household wins over the phone's own name.
        let both = CompanionProfileNames(household: ["user-1": "Dad"], ownUserID: "user-1", ownName: "dad_login")
        #expect(both.name(forUserID: "user-1") == "Dad")
    }

    @Test
    func `a row reads the kind and the profile`() {
        let profiles = CompanionProfileNames(household: ["kid": "Kids"], ownUserID: "user-1", ownName: "Alex")

        #expect(
            CompanionTargets.title(of: CompanionFixtures.session(userID: "kid"), profiles: profiles) == "Apple TV · Kids"
        )
        #expect(CompanionTargets.title(of: CompanionFixtures.session(), profiles: profiles) == "Apple TV · Alex")
        #expect(
            CompanionTargets.title(
                of: CompanionFixtures.session(deviceName: "Bedroom TV", client: "Starkfin Tizen"),
                profiles: profiles
            ) == "Samsung TV · Alex"
        )
        // No profile known: just the kind.
        #expect(CompanionTargets.title(of: CompanionFixtures.session(userID: "x"), profiles: profiles) == "Apple TV")
        #expect(CompanionTargets.title(of: CompanionFixtures.session()) == "Apple TV")
    }

    @Test
    func `another app's row adds the app`() {
        let profiles = CompanionProfileNames(household: [:], ownUserID: "user-1", ownName: "Alex")
        let web = CompanionFixtures.session(deviceName: "Attic", client: "Jellyfin Web")

        #expect(CompanionTargets.title(of: web, profiles: profiles) == "Attic · Alex · Jellyfin Web")
        #expect(CompanionTargets.title(of: web) == "Attic · Jellyfin Web")
        #expect(
            CompanionTargets.title(of: CompanionFixtures.session(deviceName: "  ", client: ""), profiles: profiles)
                == "TV · Alex · Jellyfin"
        )
    }

    @Test
    func `Starkfin-other is never shown`() {
        let profiles = CompanionProfileNames(household: [:], ownUserID: "user-1", ownName: "Alex")

        for client in ["Starkfin tvOS", "Starkfin Tizen", "Starkfin webOS", "Starkfin Web", "Starkfin Android TV", "Starkfin iOS"] {
            let session = CompanionFixtures.session(deviceName: "Den", client: client)
            #expect(!CompanionTargets.title(of: session, profiles: profiles).contains("Starkfin-other"))
            #expect(!CompanionTargets.title(of: session).contains("Starkfin-other"))
            #expect(!CompanionTargets.appName(client: client).contains("Starkfin-other"))
        }
    }

    @Test
    func `a row says what the TV is playing`() {
        #expect(
            CompanionTargets.nowPlayingLine(of: CompanionFixtures.session(nowPlaying: CompanionFixtures.episode))
                == "Severance · S1:E2 · Half Loop"
        )
        #expect(CompanionTargets.nowPlayingLine(of: CompanionFixtures.session(nowPlaying: CompanionFixtures.movie)) == "Dune · 2021")
        #expect(CompanionTargets.nowPlayingLine(of: CompanionFixtures.session()) == nil)
    }

    @Test
    func `the latest session wins whatever the order it is listed in`() {
        let sessions = [
            CompanionFixtures.session(id: "new", secondsAgo: 5),
            CompanionFixtures.session(id: "old", secondsAgo: 300),
        ]

        #expect(targets(sessions).map(\.id) == ["new"])
    }

    @Test
    func `the viewer's own TVs and the household's are listed together`() {
        let household = CompanionViewer(userID: "user-1", deviceID: "iOS_phone", householdUserIDs: ["user-2"])
        let sessions = [
            CompanionFixtures.session(id: "kids", deviceID: "tvOS_bedroom", deviceName: "Bedroom", userID: "user-2"),
            CompanionFixtures.session(id: "mine", deviceID: "tvOS_livingroom", deviceName: "Living Room", userID: "user-1"),
            CompanionFixtures.session(id: "other", deviceID: "tvOS_den", deviceName: "Den", userID: "user-3"),
        ]

        #expect(targets(sessions, viewer: household).map(\.id) == ["kids", "mine"])
    }

    @Test
    func `the same name is ordered by device id`() {
        let sessions = [
            CompanionFixtures.session(id: "b", deviceID: "tvOS_b", deviceName: "Living Room"),
            CompanionFixtures.session(id: "a", deviceID: "tvOS_a", deviceName: "Living Room"),
        ]

        #expect(targets(sessions).map(\.id) == ["a", "b"])
    }

    @Test
    func `names are ordered by name within an app`() {
        let sessions = [
            CompanionFixtures.session(id: "z", deviceID: "tvOS_z", deviceName: "Zed"),
            CompanionFixtures.session(id: "a", deviceID: "tvOS_a", deviceName: "Attic"),
        ]

        #expect(targets(sessions).map(\.id) == ["a", "z"])
    }
}
