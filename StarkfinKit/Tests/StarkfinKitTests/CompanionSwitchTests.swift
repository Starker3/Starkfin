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

/// The phone's side of the TV profile switch (NER-1026, spec §1): when a refused Play offers it, what the sheet says,
/// and how "Switch Apple TV to main" goes.
struct CompanionSwitchTests {

    private let now = CompanionFixtures.now
    private let request = CompanionPlayRequest(command: .playNow, itemIDs: ["movie-9"], startPositionTicks: 0)
    private let kidsTV = CompanionFixtures.session(id: "kids-session", deviceID: "tvOS_bedroom", userID: "kids")

    private func offer(
        refusal: String? = "profile-limits",
        route: CompanionRoute = .homestead,
        session: CompanionSession? = nil,
        tvProfileName: String? = "Kids",
        device: String = "iPhone"
    ) -> CompanionSwitchOffer? {
        CompanionSwitchRules.offer(
            refusal: refusal,
            route: route,
            session: session ?? kidsTV,
            request: request,
            titleName: "Non Sequitur",
            tvTitle: "Apple TV · Kids",
            tvKind: "Apple TV",
            tvProfileName: tvProfileName,
            phoneProfileName: "main",
            device: device
        )
    }

    /// A switch whose request Homestead took.
    private func started() -> CompanionSwitchFlow {
        var flow = CompanionSwitchFlow(startedAt: now)
        flow.requestAccepted(requestID: "r1")
        return flow
    }

    @Test
    func `a refused title on another profile's TV offers the switch`() {
        let offer = offer()

        #expect(offer?.deviceID == "tvOS_bedroom")
        #expect(offer?.sessionID == "kids-session")
        #expect(offer?.tvUserID == "kids")
        #expect(offer?.request == request)
    }

    @Test
    func `other refusals, this profile's own TVs and TVs with no profile keep the toast`() {
        #expect(offer(refusal: nil) == nil)
        #expect(offer(refusal: "main-account-required") == nil)
        #expect(offer(route: .jellyfin) == nil)
        #expect(offer(session: CompanionFixtures.session(id: "kids-session", deviceID: "tvOS_bedroom", userID: nil)) == nil)
    }

    @Test
    func `the sheet's words`() {
        let offer = offer()

        #expect(offer?.title == "Non Sequitur can't play on Apple TV · Kids")
        #expect(offer?.message == "Kids's age limit or libraries don't include it.")
        #expect(offer?.switchTVButton == "Switch Apple TV to main")
        #expect(offer?.switchPhoneButton == "Switch this phone to Kids")
    }

    @Test
    func `an iPad switches this iPad`() {
        #expect(offer(device: "iPad")?.switchPhoneButton == "Switch this iPad to Kids")
    }

    @Test
    func `without the TV's profile name the sheet names the TV and can't switch the phone`() {
        let offer = offer(tvProfileName: nil)

        #expect(offer?.message == "Apple TV's age limit or libraries don't include it.")
        #expect(offer?.switchPhoneButton == nil)
    }

    @Test
    func `the switching words`() {
        let offer = offer()

        #expect(offer?.switching == "Switching Apple TV…")
        #expect(offer?.pinNeeded == "Apple TV needs the household PIN to switch to main.")
        #expect(offer?.failed == "Apple TV didn't switch. Try on the TV.")
        #expect(CompanionCopy.enterHouseholdPin == "Enter household PIN")
    }

    @Test
    func `an episode is named by its show`() {
        #expect(CompanionSwitchRules.titleName(isEpisode: true, name: "Half Loop", seriesName: "Severance") == "Severance")
        #expect(CompanionSwitchRules.titleName(isEpisode: false, name: "Non Sequitur", seriesName: nil) == "Non Sequitur")
        #expect(CompanionSwitchRules.titleName(isEpisode: true, name: "Half Loop", seriesName: " ") == "Half Loop")
        #expect(CompanionSwitchRules.titleName(isEpisode: false, name: nil, seriesName: nil) == "This title")
    }

    @Test
    func `the switch starts by sending, and Homestead's refusal fails it`() {
        var flow = CompanionSwitchFlow(startedAt: now)
        #expect(flow.phase == .sending)
        #expect(!flow.isFinished)

        flow.requestRefused()
        #expect(flow.phase == .failed)
        #expect(flow.isFinished)
    }

    @Test
    func `Homestead's request id is kept`() {
        let flow = started()

        #expect(flow.requestID == "r1")
        #expect(flow.phase == .sending)
    }

    @Test
    func `no answer within 15 seconds fails`() {
        var flow = started()

        flow.read(.state(.sent), now: now.addingTimeInterval(14.9))
        #expect(flow.phase == .sending)

        flow.tick(now: now.addingTimeInterval(15))
        #expect(flow.phase == .failed)
    }

    @Test
    func `waiting for the PIN lasts until the request's minute is up`() {
        var flow = started()

        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))
        #expect(flow.phase == .waitingForPin)

        flow.tick(now: now.addingTimeInterval(59))
        #expect(flow.phase == .waitingForPin)

        flow.tick(now: now.addingTimeInterval(60))
        #expect(flow.phase == .waitingForPin)

        flow.tick(now: now.addingTimeInterval(64.9))
        #expect(flow.phase == .waitingForPin)

        flow.tick(now: now.addingTimeInterval(65))
        #expect(flow.phase == .failed)
    }

    @Test
    func `a tick at the minute gives a late Switched its 5 seconds`() {
        var flow = started()
        flow.read(.state(.approved), now: now.addingTimeInterval(2))

        flow.tick(now: now.addingTimeInterval(60))
        #expect(flow.phase == .switching)

        flow.read(.state(.switched), now: now.addingTimeInterval(62))
        #expect(flow.phase == .switched)

        var listed = started()
        listed.read(.state(.waitingForPin), now: now.addingTimeInterval(2))
        listed.tick(now: now.addingTimeInterval(61))
        listed.read(.tvOnPhoneProfile, now: now.addingTimeInterval(63))
        #expect(listed.phase == .switched)
    }

    @Test
    func `a TV that didn't get the approval keeps the flow waiting`() {
        var flow = started()
        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))

        flow.pinAnswered(.tvDidntGet, mainName: "main", tvKind: "Apple TV")
        #expect(flow.pinMessage == "Apple TV didn't get that. Enter the PIN on the TV.")
        #expect(flow.phase == .waitingForPin)
        #expect(offer()?.tvDidntGet == "Apple TV didn't get that. Enter the PIN on the TV.")
    }

    @Test
    func `the TV switching, or showing up on this profile, finishes it`() {
        var reported = started()
        reported.read(.state(.switched), now: now.addingTimeInterval(3))
        #expect(reported.phase == .switched)
        #expect(reported.isFinished)

        var listed = started()
        listed.read(.tvOnPhoneProfile, now: now.addingTimeInterval(3))
        #expect(listed.phase == .switched)
    }

    @Test
    func `a decline or a forgotten request fails`() {
        for answer: CompanionSwitchAnswer in [.state(.declined), .gone] {
            var flow = started()
            flow.read(answer, now: now.addingTimeInterval(3))

            #expect(flow.phase == .failed)
        }
    }

    @Test
    func `a failed read changes nothing`() {
        var flow = started()

        flow.read(.failed, now: now.addingTimeInterval(1))
        #expect(flow.phase == .sending)

        flow.read(.state(.sent), now: now.addingTimeInterval(2))
        #expect(flow.phase == .sending)
    }

    @Test
    func `an accepted PIN waits for the TV, and a late read doesn't ask again`() {
        var flow = started()
        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))

        flow.pinAnswered(.accepted, mainName: "main", tvKind: "Apple TV")
        #expect(flow.phase == .switching)

        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(4))
        #expect(flow.phase == .switching)

        flow.read(.state(.approved), now: now.addingTimeInterval(5))
        #expect(flow.phase == .switching)

        flow.read(.state(.switched), now: now.addingTimeInterval(6))
        #expect(flow.phase == .switched)
    }

    @Test
    func `a wrong PIN, too many or an unchecked one says so`() {
        var flow = started()
        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))

        flow.pinAnswered(.wrong, mainName: "main", tvKind: "Apple TV")
        #expect(flow.pinMessage == "That isn't main's household PIN.")
        #expect(flow.phase == .waitingForPin)

        // A 429 can be the household remote's shared command limit, not only wrong PINs (Task 2 review m3).
        flow.pinAnswered(.tooMany, mainName: "main", tvKind: "Apple TV")
        #expect(flow.pinMessage == "Too many tries. Try again shortly.")

        flow.pinAnswered(.unchecked, mainName: "main", tvKind: "Apple TV")
        #expect(flow.pinMessage == "Couldn't check that PIN with the server. Try again.")

        // A 409 is also Homestead with no household PIN to check (final review).
        flow.pinAnswered(.notWaiting, mainName: "main", tvKind: "Apple TV")
        #expect(flow.pinMessage == "Enter the PIN on the TV.")
        #expect(flow.phase == .waitingForPin)
    }

    @Test
    func `a PIN no longer waited for says to enter it on the TV until a read moves on`() {
        var flow = started()
        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))

        flow.pinAnswered(.notWaiting, mainName: "main", tvKind: "Apple TV")
        #expect(flow.pinMessage == "Enter the PIN on the TV.")

        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(3))
        #expect(flow.pinMessage == "Enter the PIN on the TV.")

        flow.read(.state(.approved), now: now.addingTimeInterval(4))
        #expect(flow.phase == .switching)
        #expect(flow.pinMessage == nil)
    }

    @Test
    func `a PIN the TV didn't get, or one no longer waited for, leaves a hint to enter it on the TV`() {
        for answer: CompanionSwitchPinResult in [.tvDidntGet, .notWaiting] {
            var flow = started()
            flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))
            #expect(!flow.hintsPinOnTV)

            flow.pinAnswered(answer, mainName: "main", tvKind: "Apple TV")
            flow.read(.state(.approved), now: now.addingTimeInterval(4))

            #expect(flow.phase == .switching)
            #expect(flow.hintsPinOnTV)
        }

        #expect(offer()?.pinOnTVHint == "If Apple TV still asks, enter the PIN on the TV.")
    }

    @Test
    func `a PIN that reached the TV leaves no hint`() {
        var flow = started()
        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))

        flow.pinAnswered(.accepted, mainName: "main", tvKind: "Apple TV")
        flow.read(.state(.approved), now: now.addingTimeInterval(4))
        #expect(flow.phase == .switching)
        #expect(!flow.hintsPinOnTV)

        var approvedOnTV = started()
        approvedOnTV.read(.state(.approved), now: now.addingTimeInterval(4))
        #expect(!approvedOnTV.hintsPinOnTV)
    }

    @Test
    func `a finished switch ignores later answers`() {
        var flow = started()
        flow.requestRefused()

        flow.read(.state(.switched), now: now.addingTimeInterval(3))
        flow.pinAnswered(.accepted, mainName: "main", tvKind: "Apple TV")
        flow.tick(now: now.addingTimeInterval(90))

        #expect(flow.phase == .failed)
    }

    @Test
    func `an expiry is watched 5 more seconds for a late Switched`() {
        var flow = started()
        flow.read(.state(.waitingForPin), now: now.addingTimeInterval(2))

        flow.read(.state(.expired), now: now.addingTimeInterval(58))
        #expect(flow.phase == .waitingForPin)
        #expect(!flow.isFinished)

        flow.tick(now: now.addingTimeInterval(62))
        #expect(flow.phase == .waitingForPin)

        flow.read(.state(.switched), now: now.addingTimeInterval(62.9))
        #expect(flow.phase == .switched)

        var listed = started()
        listed.read(.state(.expired), now: now.addingTimeInterval(10))
        listed.read(.tvOnPhoneProfile, now: now.addingTimeInterval(12))
        #expect(listed.phase == .switched)
    }

    @Test
    func `an expiry with nothing after 5 seconds fails`() {
        var flow = started()
        flow.read(.state(.approved), now: now.addingTimeInterval(2))
        flow.read(.state(.expired), now: now.addingTimeInterval(60))

        flow.read(.state(.expired), now: now.addingTimeInterval(64.9))
        #expect(!flow.isFinished)

        flow.tick(now: now.addingTimeInterval(65))
        #expect(flow.phase == .failed)
    }

    @Test
    func `PIN answers read from Homestead's status`() {
        #expect(CompanionSwitchRules.pinResult(status: 204) == .accepted)
        #expect(CompanionSwitchRules.pinResult(status: 400) == .wrong)
        #expect(CompanionSwitchRules.pinResult(status: 429) == .tooMany)
        #expect(CompanionSwitchRules.pinResult(status: 404) == .notWaiting)
        #expect(CompanionSwitchRules.pinResult(status: 409) == .notWaiting)
        #expect(CompanionSwitchRules.pinResult(status: 503) == .tvDidntGet)
        #expect(CompanionSwitchRules.pinResult(status: nil) == .unchecked)
        #expect(CompanionSwitchRules.pinResult(status: 500) == .unchecked)
    }
}
