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

/// The connection to a TV (iOS part 4 spec §1–§2; plan rulings P5 and P6): following the TV by its device id, ending
/// when it's gone, how often sessions are read, and the companion's words.
struct CompanionLinkTests {

    private let now = CompanionFixtures.now
    private let seen = CompanionLink(deviceID: "tvOS_livingroom", name: "Living Room", hasBeenSeen: true)

    @Test
    func `a listed TV stays connected under its current name`() {
        let link = CompanionLink(deviceID: "tvOS_livingroom", name: "Old name", misses: 2)

        #expect(
            CompanionLinkRules.update(link, targets: [CompanionFixtures.session(deviceName: "Living Room")])
                == .connected(CompanionLink(deviceID: "tvOS_livingroom", name: "Apple TV", kind: "Apple TV", misses: 0, hasBeenSeen: true))
        )

        let profiles = CompanionProfileNames(household: ["user-1": "Kids"])
        #expect(
            CompanionLinkRules.update(link, targets: [CompanionFixtures.session()], profiles: profiles)
                == .connected(CompanionLink(
                    deviceID: "tvOS_livingroom",
                    name: "Apple TV · Kids",
                    kind: "Apple TV",
                    misses: 0,
                    hasBeenSeen: true
                ))
        )
    }

    @Test
    func `a TV missing once or twice stays connected`() {
        var once = seen
        once.misses = 1
        var twice = seen
        twice.misses = 2

        #expect(CompanionLinkRules.update(seen, targets: []) == .connected(once))
        #expect(CompanionLinkRules.update(once, targets: []) == .connected(twice))
    }

    @Test
    func `a TV missing three reads in a row ends the connection with a note`() {
        var twice = seen
        twice.misses = 2

        #expect(CompanionLinkRules.update(twice, targets: []) == .ended(notice: "Living Room is no longer available."))
    }

    @Test
    func `a remembered TV not listed since launch is forgotten quietly`() {
        let remembered = CompanionLink(deviceID: "tvOS_livingroom", name: "Living Room", misses: 2)

        #expect(CompanionLinkRules.update(remembered, targets: []) == .ended(notice: nil))
    }

    @Test
    func `another TV being listed doesn't count`() {
        var once = seen
        once.misses = 1

        #expect(CompanionLinkRules.update(seen, targets: [CompanionFixtures.session(deviceID: "tizen_1")]) == .connected(once))
    }

    @Test
    func `sessions are read every second while a sheet or the bar shows`() {
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: true,
            isConnected: false,
            isShowingSheet: true,
            isShowingBar: false,
            startingUntil: nil,
            now: now
        ) == 1)
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: true,
            isConnected: true,
            isShowingSheet: false,
            isShowingBar: true,
            startingUntil: nil,
            now: now
        ) == 1)
    }

    @Test
    func `after a Play, every second for a while, then every 10 seconds while connected`() {
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: true,
            isConnected: true,
            isShowingSheet: false,
            isShowingBar: false,
            startingUntil: now.addingTimeInterval(5),
            now: now
        ) == 1)
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: true,
            isConnected: true,
            isShowingSheet: false,
            isShowingBar: false,
            startingUntil: now.addingTimeInterval(-1),
            now: now
        ) == 10)
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: true,
            isConnected: false,
            isShowingSheet: false,
            isShowingBar: false,
            startingUntil: now.addingTimeInterval(-1),
            now: now
        ) == nil)
    }

    @Test
    func `nothing is read in the background, or when there's nothing to follow`() {
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: false,
            isConnected: true,
            isShowingSheet: true,
            isShowingBar: true,
            startingUntil: nil,
            now: now
        ) == nil)
        #expect(CompanionLinkRules.pollSeconds(
            isAppActive: true,
            isConnected: false,
            isShowingSheet: false,
            isShowingBar: false,
            startingUntil: nil,
            now: now
        ) == nil)
    }

    @Test
    func `the companion's words`() {
        #expect(CompanionCopy.noTVs == "No TVs found. Open Starkfin on the TV, signed in to the same profile.")
        #expect(CompanionCopy.serverUnreachable == "Couldn't reach the server.")
        #expect(CompanionCopy.playOnMenuTitle == "Play on…")
        #expect(CompanionCopy.gone(name: "Living Room") == "Living Room is no longer available.")
        #expect(CompanionCopy.unreachable(name: "Living Room") == "Couldn't reach Living Room")
        #expect(CompanionCopy.playOn(name: "Living Room") == "Play on Living Room")
        #expect(CompanionCopy.playingOn(name: "Living Room") == "Playing on Living Room")
        #expect(CompanionCopy.nothingPlaying(name: "Living Room") == "Nothing is playing on Living Room.")
        #expect(CompanionCopy.thisDevice("iPhone") == "This iPhone")
    }
}
