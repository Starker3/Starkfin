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

/// The phone's PIN for a play held on Who's Watching (NER-1035; Homestead 1.0.5): the TV opens a held-play request
/// naming the kind of PIN, the phone finds it after its Play and offers the PIN, and whichever side gets the right PIN
/// first plays the title.
struct HeldPlayTests {

    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try String(decoding: encoder.encode(value), as: UTF8.self)
    }

    private func request(
        _ state: TVSwitchState? = .waitingForPin,
        kind: HeldPlayPinKind? = .profile,
        id: String = "r1",
        name: String? = "Kids"
    ) -> HeldPlayStatus {
        HeldPlayStatus(requestID: id, state: state, profileID: "kids", profileName: name, pinKind: kind)
    }

    private func prompt(kind: HeldPlayPinKind, profileName: String? = "Kids", mainName: String? = "main") -> HeldPlayPrompt {
        HeldPlayPrompt(
            requestID: "r1",
            sessionID: "s1",
            deviceID: "tvOS_livingroom",
            pinKind: kind,
            titleName: "Bluey",
            tvTitle: "Apple TV · Kids",
            tvKind: "Apple TV",
            profileName: profileName,
            mainName: mainName
        )
    }

    // MARK: - Protocol

    @Test
    func `the PIN kinds use Homestead's names and read in any case`() {
        #expect(HeldPlayPinKind.household.rawValue == "Household")
        #expect(HeldPlayPinKind.profile.rawValue == "Profile")
        #expect(HeldPlayPinKind.tvOnly.rawValue == "TVOnly")
        #expect(HeldPlayPinKind(homestead: "tvonly") == .tvOnly)
        #expect(HeldPlayPinKind(homestead: " Household ") == .household)
        #expect(HeldPlayPinKind(homestead: "Lock") == nil)
    }

    @Test
    func `the TV's request names the kind of PIN`() throws {
        #expect(try json(HeldPlayRequestBody(pinKind: .household)) == #"{"PinKind":"Household"}"#)
        #expect(try json(HeldPlayRequestBody(pinKind: .tvOnly)) == #"{"PinKind":"TVOnly"}"#)
    }

    @Test
    func `the routes sit under Homestead's household remote`() {
        #expect(HeldPlayAPI.openPath == "/plugins/homestead/remote/held-play")
        #expect(HeldPlayAPI.sessionPath(sessionID: "abc123") == "/plugins/homestead/remote/sessions/abc123/held-play")
    }

    @Test
    func `a session's held play decodes from PascalCase`() throws {
        let text = #"{"RequestId":"r1","State":"WaitingForPin","ProfileId":"kids","ProfileName":"Kids","PinKind":"Profile","ExpiresAt":"2026-11-24T08:00:00Z"}"#
        let status = try HomesteadJSON.decode(HeldPlayStatus.self, from: Data(text.utf8))

        #expect(status == HeldPlayStatus(
            requestID: "r1",
            state: .waitingForPin,
            profileID: "kids",
            profileName: "Kids",
            pinKind: .profile,
            expiresAt: "2026-11-24T08:00:00Z"
        ))
    }

    @Test
    func `the switch route's answer for a held play reads its state (Homestead 1.0.5's view)`() throws {
        // `GET switch/{id}` for a held play answers with the held-play view, not the switch's fields.
        let text = #"{"RequestId":"0123456789abcdef0123456789abcdef","State":"Approved","ProfileId":"kids","ProfileName":"Kids","PinKind":"Household","ExpiresAt":"2026-11-24T08:00:00.1234567Z"}"#

        let held = try HomesteadJSON.decode(HeldPlayStatus.self, from: Data(text.utf8))
        #expect(held.state == .approved)
        #expect(held.pinKind == .household)

        // The switch's own type tolerates it too.
        let asSwitch = try HomesteadJSON.decode(TVSwitchStatus.self, from: Data(text.utf8))
        #expect(asSwitch.state == .approved)
    }

    @Test
    func `an unknown state or kind reads as none`() throws {
        let text = #"{"RequestId":"r1","State":"Pending","PinKind":"Fingerprint"}"#
        let status = try HomesteadJSON.decode(HeldPlayStatus.self, from: Data(text.utf8))

        #expect(status.state == nil)
        #expect(status.pinKind == nil)
    }

    @Test
    func `the TV's ticket is the switch's`() throws {
        let ticket = try HomesteadJSON.decode(TVSwitchTicket.self, from: Data(#"{"RequestId":"r1","ExpiresAt":"x"}"#.utf8))

        #expect(ticket.requestID == "r1")
    }

    // MARK: - The TV

    @Test
    func `a profile lock in force is typed on the TV`() {
        #expect(HeldPlayTVRules.pinKind(isLocked: true, ownPin: .server(profileID: "kids"), isServerMain: false) == .tvOnly)
        #expect(HeldPlayTVRules.pinKind(isLocked: true, ownPin: nil, isServerMain: true) == .tvOnly)
    }

    @Test
    func `a household profile's PIN on the server is the profile's`() {
        #expect(HeldPlayTVRules.pinKind(isLocked: false, ownPin: .server(profileID: "kids"), isServerMain: false) == .profile)
    }

    @Test
    func `a household profile's PIN that can't be checked now stays on the TV`() {
        #expect(HeldPlayTVRules.pinKind(isLocked: false, ownPin: .unavailable, isServerMain: false) == .tvOnly)
        #expect(HeldPlayTVRules.pinKind(isLocked: false, ownPin: .noPin, isServerMain: false) == .tvOnly)
    }

    @Test
    func `a household main asked with its PIN on the server is the household PIN`() {
        #expect(HeldPlayTVRules.pinKind(isLocked: false, ownPin: nil, isServerMain: true) == .household)
    }

    @Test
    func `any other account's PIN on this TV is typed on the TV`() {
        #expect(HeldPlayTVRules.pinKind(isLocked: false, ownPin: nil, isServerMain: false) == .tvOnly)
    }

    @Test
    func `the TV reports switched when the profile opened, declined otherwise`() {
        #expect(HeldPlayTVRules.report(opened: true) == .switched)
        #expect(HeldPlayTVRules.report(opened: false) == .declined)
    }

    @Test
    func `only a 204 redeems the phone's approval`() {
        #expect(HeldPlayTVRules.redeemed(status: 204))
        for status in [200, 202, 404, 409, 500, nil] as [Int?] {
            #expect(!HeldPlayTVRules.redeemed(status: status))
        }
    }

    @Test
    func `a redeem is tried again once after a server error or a timeout`() {
        #expect(HeldPlayTVRules.retriesRedeem(status: 500, isTimeout: false))
        #expect(HeldPlayTVRules.retriesRedeem(status: 502, isTimeout: false))
        #expect(HeldPlayTVRules.retriesRedeem(status: nil, isTimeout: true))
        for status in [404, 409, 400, 401, nil] as [Int?] {
            #expect(!HeldPlayTVRules.retriesRedeem(status: status, isTimeout: false))
        }
    }

    // MARK: - The TV: an approval's route (ruling b)

    @Test
    func `an approval for the open held play is the held play's while the TV asks`() {
        #expect(HeldPlayTVRules.route(approvalID: "r1", openedID: "r1", isOpening: false, isAsking: true) == .heldPlay)
    }

    @Test
    func `an approval for another request goes to the switch coordinator`() {
        #expect(HeldPlayTVRules.route(approvalID: "r2", openedID: "r1", isOpening: false, isAsking: true) == .switchCoordinator)
        #expect(HeldPlayTVRules.route(approvalID: "r1", openedID: "r1", isOpening: false, isAsking: false) == .switchCoordinator)
        #expect(HeldPlayTVRules.route(approvalID: "r1", openedID: nil, isOpening: false, isAsking: true) == .switchCoordinator)
        #expect(HeldPlayTVRules.route(approvalID: "r1", openedID: nil, isOpening: true, isAsking: false) == .switchCoordinator)
    }

    @Test
    func `race: an approval before H1's answer is held, then matched`() {
        // The phone found Homestead's request and its PIN was taken before the TV's POST answered.
        #expect(HeldPlayTVRules.route(approvalID: "r1", openedID: nil, isOpening: true, isAsking: true) == .holdUntilOpened)
        #expect(HeldPlayTVRules.afterOpened(heldApprovalID: "r1", openedID: "r1", isStillAsking: true) == .approve("r1"))
    }

    @Test
    func `race: a held approval that isn't the held play's goes on to the switch coordinator`() {
        #expect(HeldPlayTVRules.afterOpened(heldApprovalID: "r9", openedID: "r1", isStillAsking: true) == .passOn("r9"))
    }

    @Test
    func `race: H1 failed or never answered, so a held approval goes on`() {
        #expect(HeldPlayTVRules.afterOpened(heldApprovalID: "r1", openedID: nil, isStillAsking: true) == .passOn("r1"))
    }

    @Test
    func `race: the TV ended before H1 answered, so its own approval is dropped`() {
        #expect(HeldPlayTVRules.afterOpened(heldApprovalID: "r1", openedID: "r1", isStillAsking: false) == .drop)
    }

    @Test
    func `nothing held, nothing to do once H1 answers`() {
        #expect(HeldPlayTVRules.afterOpened(heldApprovalID: nil, openedID: "r1", isStillAsking: true) == .none)
    }

    // MARK: - The TV: Back during the redeem (ruling c)

    @Test
    func `Back with no redeem in flight ends at once`() {
        #expect(HeldPlayTVRules.tvEnded(isRedeeming: false) == .endNow)
    }

    @Test
    func `race: Back during the redeem waits for it`() {
        #expect(HeldPlayTVRules.tvEnded(isRedeeming: true) == .waitForRedeem)
    }

    @Test
    func `race: Back during the redeem, then a 204, plays`() {
        #expect(HeldPlayTVRules.tvEnded(isRedeeming: true) == .waitForRedeem)
        #expect(HeldPlayTVRules.afterRedeem(status: 204, isStillRequest: true, isAsking: false, isWaitingOnRedeem: true) == .play)
    }

    @Test
    func `race: Back during the redeem, then a 409, lets the Cancel stand`() {
        #expect(HeldPlayTVRules.afterRedeem(status: 409, isStillRequest: true, isAsking: false, isWaitingOnRedeem: true) == .cancelStands)
        #expect(HeldPlayTVRules.afterRedeem(status: nil, isStillRequest: true, isAsking: false, isWaitingOnRedeem: true) == .cancelStands)
    }

    @Test
    func `a 204 while the TV still asks closes its prompt and plays`() {
        #expect(HeldPlayTVRules.afterRedeem(status: 204, isStillRequest: true, isAsking: true, isWaitingOnRedeem: false) == .play)
    }

    @Test
    func `a refused redeem while the TV still asks leaves its prompt`() {
        #expect(HeldPlayTVRules.afterRedeem(status: 409, isStillRequest: true, isAsking: true, isWaitingOnRedeem: false) == .keepAsking)
    }

    @Test
    func `race: the TV's own PIN during the redeem already played, so the 204 is ignored`() {
        #expect(HeldPlayTVRules.afterRedeem(status: 204, isStillRequest: false, isAsking: false, isWaitingOnRedeem: false) == .ignore)
        #expect(HeldPlayTVRules.afterRedeem(status: 204, isStillRequest: true, isAsking: false, isWaitingOnRedeem: false) == .ignore)
    }

    // MARK: - The phone: finding the request

    @Test
    func `the phone looks about once a second for six seconds`() {
        #expect(HeldPlayWatch.windowSeconds == 6)
        #expect(HeldPlayWatch.readSeconds == 1)
    }

    @Test
    func `a request waiting for a PIN opens the sheet`() {
        var watch = HeldPlayWatch(startedAt: start)

        #expect(watch.read(.request(request()), now: at(1)) == .show(request()))
    }

    @Test
    func `no request yet keeps looking until six seconds`() {
        var watch = HeldPlayWatch(startedAt: start)

        #expect(watch.read(.none, now: at(1)) == .keepReading)
        #expect(watch.read(.failed, now: at(3)) == .keepReading)
        #expect(watch.read(.none, now: at(5.9)) == .keepReading)
        #expect(watch.read(.none, now: at(6)) == .stop)
    }

    @Test
    func `a request that isn't waiting for a PIN is an old one: keep looking`() {
        var watch = HeldPlayWatch(startedAt: start)

        for state in [TVSwitchState.sent, .approved, .switched, .declined, .expired, nil] {
            #expect(watch.read(.request(request(state)), now: at(2)) == .keepReading)
        }
    }

    @Test
    func `a read sent inside the window opens the sheet`() {
        var watch = HeldPlayWatch(startedAt: start)

        #expect(watch.read(.request(request()), now: at(5.9)) == .show(request()))
    }

    @Test
    func `a read sent after the window doesn't`() {
        var watch = HeldPlayWatch(startedAt: start)

        // A slow read pushed the next one past 6 s.
        #expect(watch.read(.request(request()), now: at(6.1)) == .stop)
    }

    @Test
    func `a refusal stops looking`() {
        var watch = HeldPlayWatch(startedAt: start)

        #expect(watch.read(.refused, now: at(1)) == .stop)
        #expect(watch.read(.none, now: at(2)) == .stop)
    }

    @Test
    func `the sheet opens once`() {
        var watch = HeldPlayWatch(startedAt: start)

        #expect(watch.read(.request(request()), now: at(1)) == .show(request()))
        #expect(watch.read(.request(request()), now: at(2)) == .stop)
    }

    @Test
    func `a malformed request id is never followed`() {
        var watch = HeldPlayWatch(startedAt: start)

        #expect(watch.read(.request(request(id: "../pin")), now: at(1)) == .keepReading)
    }

    @Test
    func `what the phone's read status means`() {
        #expect(HeldPlayWatch.answer(status: 404) == .none)
        for status in [400, 401, 403] {
            #expect(HeldPlayWatch.answer(status: status) == .refused)
        }
        for status in [500, 503, 429, nil] as [Int?] {
            #expect(HeldPlayWatch.answer(status: status) == .failed)
        }
    }

    // MARK: - The phone: the sheet's words (spec §1)

    @Test
    func `the title names the TV and its profile`() {
        #expect(prompt(kind: .profile).title == "Apple TV · Kids is waiting for a PIN")
    }

    @Test
    func `a profile's PIN names the profile and the title`() {
        let words = prompt(kind: .profile)

        #expect(words.message == "Type Kids's PIN to play Bluey there, or type it on the TV.")
        #expect(words.messageLead == "Type Kids's PIN to play ")
        #expect(words.messageTail == " there, or type it on the TV.")
        #expect(words.takesPin)
    }

    @Test
    func `a profile's PIN without the profile's name`() {
        #expect(prompt(kind: .profile, profileName: nil).message == "Type the profile's PIN to play Bluey there, or type it on the TV.")
        #expect(prompt(kind: .profile, profileName: " ").message == "Type the profile's PIN to play Bluey there, or type it on the TV.")
    }

    @Test
    func `the household PIN`() {
        let words = prompt(kind: .household)

        #expect(words.message == "Type the household PIN to play Bluey there, or type it on the TV.")
        #expect(words.takesPin)
        #expect(words.pinButton == "Enter household PIN")
    }

    @Test
    func `a TV-only PIN has no field`() {
        let words = prompt(kind: .tvOnly)

        #expect(words.message == "Type the PIN on the TV.")
        #expect(words.messageLead == "Type the PIN on the TV.")
        #expect(words.messageTail == "")
        #expect(!words.takesPin)
    }

    @Test
    func `the PIN button names the kind`() {
        #expect(prompt(kind: .profile).pinButton == "Enter PIN")
    }

    @Test
    func `a wrong household PIN names the main account`() {
        #expect(prompt(kind: .household).wrongPin(profileWording: "Incorrect pin for Kids") == "That isn't main's household PIN.")
        #expect(prompt(kind: .household, mainName: nil).wrongPin(profileWording: "x") == "That isn't the household PIN.")
    }

    @Test
    func `a wrong profile PIN uses the app's wording for that profile`() {
        #expect(prompt(kind: .profile).wrongPin(profileWording: "Incorrect pin for Kids") == "Incorrect pin for Kids")
    }

    @Test
    func `the prompt from a session's request`() {
        let made = HeldPlayPrompt(
            request(kind: nil, name: ""),
            sessionID: "s1",
            deviceID: "tvOS_livingroom",
            titleName: "Bluey",
            tvTitle: "Apple TV · Kids",
            tvKind: "Apple TV",
            knownProfileName: "Kids",
            mainName: "main"
        )

        // An unknown kind is typed on the TV; Homestead's empty name falls back to the phone's.
        #expect(made.pinKind == .tvOnly)
        #expect(made.profileName == "Kids")
        #expect(made.id == "r1")
    }

    // MARK: - The phone: following the request

    @Test
    func `the request's minute starts from its expiry`() {
        let now = Date(timeIntervalSince1970: 1_800_000_030)

        // It expires in 30 s, so Homestead opened it 30 s ago.
        #expect(HeldPlayFlow.requestStart(expiresAt: "2027-01-15T08:01:00Z", now: now) == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test
    func `the expiry reads with .NET's seven fractional digits and without a zone`() {
        let now = Date(timeIntervalSince1970: 1_800_000_030)
        let expected = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(HeldPlayFlow.requestStart(expiresAt: "2027-01-15T08:01:00.1234567Z", now: now) == expected)
        #expect(HeldPlayFlow.requestStart(expiresAt: "2027-01-15T08:01:00", now: now) == expected)
        #expect(HeldPlayFlow.requestStart(expiresAt: "2027-01-15T09:01:00+01:00", now: now) == expected)
    }

    @Test
    func `no expiry, an unreadable one or one in the future starts now`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(HeldPlayFlow.requestStart(expiresAt: nil, now: now) == now)
        #expect(HeldPlayFlow.requestStart(expiresAt: "soon", now: now) == now)
        // A server clock ahead of the phone's never makes the minute longer.
        #expect(HeldPlayFlow.requestStart(expiresAt: "2027-01-15T09:00:00Z", now: now) == now)
    }

    @Test
    func `a live read past the minute keeps the sheet: the server's clock decides`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.state(.waitingForPin), now: at(64))
        flow.tick(now: at(66))
        #expect(!flow.isFinished)

        flow.tick(now: at(70))
        #expect(flow.phase == .ended)
    }

    @Test
    func `the TV playing closes the sheet`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.state(.waitingForPin), now: at(1))
        #expect(flow.phase == .waitingForPin)

        flow.read(.state(.switched), now: at(2))
        #expect(flow.phase == .switched)
        #expect(flow.isFinished)
    }

    @Test
    func `the PIN typed on the TV first says it's playing`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.state(.switched), now: at(2))
        #expect(flow.closingNotice(tvKind: "Apple TV") == "Playing on Apple TV")
    }

    @Test
    func `the phone's own right PIN closes quietly`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.pinAnswered(.accepted, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.phase == .approved)

        flow.read(.state(.switched), now: at(3))
        #expect(flow.closingNotice(tvKind: "Apple TV") == nil)
    }

    @Test
    func `cancel on the TV, a forgotten request or a failed open closes with nothing played`() {
        for answer in [HeldPlayAnswer.state(.declined), .gone] {
            var flow = HeldPlayFlow(startedAt: start)

            flow.read(answer, now: at(1))
            #expect(flow.phase == .ended)
            #expect(flow.closingNotice(tvKind: "Apple TV") == nil)
        }
    }

    @Test
    func `an expired request waits five seconds for a late switched`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.state(.expired), now: at(60))
        #expect(!flow.isFinished)

        flow.read(.state(.switched), now: at(62))
        #expect(flow.phase == .switched)

        var late = HeldPlayFlow(startedAt: start)
        late.read(.state(.expired), now: at(60))
        late.tick(now: at(65))
        #expect(late.phase == .ended)
    }

    @Test
    func `no answer within the minute closes`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.failed, now: at(30))
        #expect(!flow.isFinished)

        flow.tick(now: at(60))
        #expect(!flow.isFinished)
        flow.tick(now: at(65))
        #expect(flow.phase == .ended)
    }

    @Test
    func `another approval moves on without the phone's PIN`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.state(.approved), now: at(1))
        #expect(flow.phase == .approved)
    }

    @Test
    func `a wrong PIN on the phone keeps the field with the usual words`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.pinAnswered(.wrong, wrongPin: "Incorrect pin for Kids", tvKind: "Apple TV")
        #expect(flow.phase == .waitingForPin)
        #expect(flow.pinMessage == "Incorrect pin for Kids")

        flow.pinAnswered(.tooMany, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.pinMessage == CompanionCopy.switchTooManyTries)

        flow.pinAnswered(.unchecked, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.pinMessage == HouseholdCopy.serverPinUnchecked)
    }

    @Test
    func `a PIN the TV didn't get, or a request no longer waiting, points to the TV`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.pinAnswered(.tvDidntGet, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.pinMessage == "Apple TV didn't get that. Enter the PIN on the TV.")

        flow.pinAnswered(.notWaiting, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.pinMessage == CompanionCopy.switchEnterPinOnTV)
        #expect(flow.phase == .waitingForPin)
    }

    @Test
    func `the right PIN clears the message`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.pinAnswered(.wrong, wrongPin: "w", tvKind: "Apple TV")
        flow.pinAnswered(.accepted, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.pinMessage == nil)
    }

    @Test
    func `a PIN answer after the end changes nothing`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.read(.state(.declined), now: at(1))
        flow.pinAnswered(.wrong, wrongPin: "w", tvKind: "Apple TV")
        #expect(flow.pinMessage == nil)
        #expect(flow.phase == .ended)
    }

    @Test
    func `a waiting read after the PIN was taken doesn't ask again`() {
        var flow = HeldPlayFlow(startedAt: start)

        flow.pinAnswered(.accepted, wrongPin: "w", tvKind: "Apple TV")
        flow.read(.state(.waitingForPin), now: at(2))
        #expect(flow.phase == .approved)
    }
}
