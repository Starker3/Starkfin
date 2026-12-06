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

/// The TV profile switch (NER-1026): the messages Homestead sends a TV, its switch routes, and what the TV does.
struct TVSwitchTests {

    private let tv = TVSwitchContext(
        deviceID: "tvOS_device1",
        currentUserID: "kids",
        isTargetStored: true,
        isLocked: false,
        targetAsksPin: false,
        canAsk: true
    )

    private func status(
        _ state: TVSwitchState? = .sent,
        target: String? = "main",
        device: String? = "tvOS_device1"
    ) -> TVSwitchStatus {
        TVSwitchStatus(state: state, targetProfileID: target, targetProfileName: "main", deviceID: device)
    }

    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try String(decoding: encoder.encode(value), as: UTF8.self)
    }

    @Test
    func `a switch request's text names its request id`() {
        #expect(TVSwitchMessage.parse("starkfin:switch-profile:v1:3f2a9c") == .switchProfile(requestID: "3f2a9c"))
        #expect(TVSwitchMessage.switchProfile(requestID: "3f2a9c").text == "starkfin:switch-profile:v1:3f2a9c")
    }

    @Test
    func `an approval's text names its request id`() {
        #expect(TVSwitchMessage.parse("starkfin:switch-approved:v1:3f2a9c") == .switchApproved(requestID: "3f2a9c"))
        #expect(TVSwitchMessage.switchApproved(requestID: "3f2a9c").text == "starkfin:switch-approved:v1:3f2a9c")
        #expect(TVSwitchMessage.switchApproved(requestID: "3f2a9c").requestID == "3f2a9c")
    }

    @Test
    func `other texts and malformed ids are ignored`() {
        let texts = [
            "hello",
            "starkfin:switch-profile:v2:abc",
            "starkfin:switch-profile:v1:",
            "starkfin:switch-profile:v1:abc def",
            "starkfin:switch-approved:v1:../x",
            "Starkfin:switch-profile:v1:abc",
            "starkfin:switch-profile:v1:" + String(repeating: "a", count: 65),
        ]

        for text in texts {
            #expect(TVSwitchMessage.parse(text) == nil)
        }
    }

    @Test
    func `spaces around the text are trimmed and ids keep their case`() {
        #expect(TVSwitchMessage.parse("  starkfin:switch-approved:v1:ABC-123\n") == .switchApproved(requestID: "ABC-123"))
        #expect(TVSwitchMessage.parse("starkfin:switch-profile:v1:" + String(repeating: "a", count: 64)) != nil)
    }

    @Test
    func `the text comes from Jellyfin's String argument, in any case`() {
        #expect(TVSwitchMessage.parse(arguments: ["String": "starkfin:switch-profile:v1:r1"]) == .switchProfile(requestID: "r1"))
        #expect(TVSwitchMessage.parse(arguments: ["string": "starkfin:switch-profile:v1:r1"]) == .switchProfile(requestID: "r1"))
        #expect(TVSwitchMessage.parse(arguments: ["Header": "starkfin:switch-profile:v1:r1"]) == nil)
        #expect(TVSwitchMessage.parse(arguments: nil) == nil)
    }

    @Test
    func `Homestead's states read in any case`() {
        #expect(TVSwitchState(homestead: "Sent") == .sent)
        #expect(TVSwitchState(homestead: "WaitingForPin") == .waitingForPin)
        #expect(TVSwitchState(homestead: "waitingforpin") == .waitingForPin)
        #expect(TVSwitchState(homestead: "Approved") == .approved)
        #expect(TVSwitchState(homestead: "SWITCHED") == .switched)
        #expect(TVSwitchState(homestead: "Declined") == .declined)
        #expect(TVSwitchState(homestead: "Expired") == .expired)
        #expect(TVSwitchState(homestead: "Lost") == nil)
    }

    @Test
    func `an expired request decodes as a known state, not as none`() throws {
        let status = try HomesteadJSON.decode(TVSwitchStatus.self, from: Data(#"{"State":"Expired","TargetProfileId":"main"}"#.utf8))

        #expect(status.state == .expired)
        #expect(TVSwitchRules.start(status, on: tv) == .ignore)
    }

    @Test
    func `a status decodes from PascalCase and camelCase`() throws {
        let pascal = #"{"State":"WaitingForPin","TargetProfileId":"main","TargetProfileName":"main","DeviceId":"tvOS_device1","ExpiresAt":"2026-11-21T08:00:00Z"}"#
        let camel = #"{"state":"switched","targetProfileId":"main","targetProfileName":"main","deviceId":"tvOS_device1"}"#

        #expect(try HomesteadJSON.decode(TVSwitchStatus.self, from: Data(pascal.utf8)) == TVSwitchStatus(
            state: .waitingForPin,
            targetProfileID: "main",
            targetProfileName: "main",
            deviceID: "tvOS_device1",
            expiresAt: "2026-11-21T08:00:00Z"
        ))
        #expect(try HomesteadJSON.decode(TVSwitchStatus.self, from: Data(camel.utf8)) == TVSwitchStatus(
            state: .switched,
            targetProfileID: "main",
            targetProfileName: "main",
            deviceID: "tvOS_device1"
        ))
    }

    @Test
    func `a state this app doesn't know reads as none`() throws {
        let status = try HomesteadJSON.decode(TVSwitchStatus.self, from: Data(#"{"State":"Pending","TargetProfileId":"main"}"#.utf8))

        #expect(status.state == nil)
        #expect(status.targetProfileID == "main")
    }

    @Test
    func `a ticket decodes its request id`() throws {
        let ticket = try HomesteadJSON.decode(
            TVSwitchTicket.self,
            from: Data(#"{"RequestId":"r1","ExpiresAt":"2026-11-21T08:00:00Z"}"#.utf8)
        )

        #expect(ticket == TVSwitchTicket(requestID: "r1", expiresAt: "2026-11-21T08:00:00Z"))
    }

    @Test
    func `the bodies use Homestead's names`() throws {
        #expect(try json(TVSwitchRequestBody(profileID: "main")) == #"{"ProfileId":"main"}"#)
        #expect(try json(TVSwitchStateBody(state: .waitingForPin)) == #"{"State":"WaitingForPin"}"#)
        #expect(try json(TVSwitchPinBody(pin: "1234")) == #"{"Pin":"1234"}"#)
    }

    @Test
    func `the routes sit under Homestead's household remote`() {
        #expect(TVSwitchAPI.requestPath(sessionID: "abc123") == "/plugins/homestead/remote/sessions/abc123/switch")
        #expect(TVSwitchAPI.statusPath(requestID: "r-1") == "/plugins/homestead/remote/switch/r-1")
        #expect(TVSwitchAPI.statePath(requestID: "r-1") == "/plugins/homestead/remote/switch/r-1/state")
        #expect(TVSwitchAPI.pinPath(requestID: "r-1") == "/plugins/homestead/remote/switch/r-1/pin")
        #expect(TVSwitchAPI.redeemPath(requestID: "r-1") == "/plugins/homestead/remote/switch/r-1/redeem")
    }

    @Test
    func `a request Homestead can't confirm is ignored`() {
        #expect(TVSwitchRules.start(nil, on: tv) == .ignore)
        #expect(TVSwitchRules.start(status(device: "tvOS_bedroom"), on: tv) == .ignore)
        #expect(TVSwitchRules.start(status(.waitingForPin), on: tv) == .ignore)
        #expect(TVSwitchRules.start(status(nil), on: tv) == .ignore)
        #expect(TVSwitchRules.start(status(target: nil), on: tv) == .ignore)
        #expect(TVSwitchRules.start(status(target: ""), on: tv) == .ignore)
    }

    @Test
    func `a TV already on the profile reports switched at once`() {
        #expect(TVSwitchRules.start(status(target: "KIDS"), on: tv) == .alreadyThere)
    }

    @Test
    func `a profile that isn't on this TV is declined`() {
        var tv = tv
        tv.isTargetStored = false

        #expect(TVSwitchRules.start(status(), on: tv) == .decline)
    }

    @Test
    func `without a PIN the TV switches at once`() {
        #expect(TVSwitchRules.start(status(), on: tv) == .switchNow)
        #expect(TVSwitchRules.start(status(device: nil), on: tv) == .switchNow)
    }

    @Test
    func `a lock or the account's PIN switch asks for a PIN`() {
        var locked = tv
        locked.isLocked = true
        var asks = tv
        asks.targetAsksPin = true

        #expect(TVSwitchRules.start(status(), on: locked) == .askPin)
        #expect(TVSwitchRules.start(status(), on: asks) == .askPin)
    }

    @Test
    func `a PIN with no way to ask is declined`() {
        var tv = tv
        tv.canAsk = false

        #expect(TVSwitchRules.start(status(), on: tv) == .switchNow)

        tv.targetAsksPin = true
        #expect(TVSwitchRules.start(status(), on: tv) == .decline)
    }

    @Test
    func `what the TV reports after its prompt`() {
        #expect(TVSwitchRules.report(after: .switched) == .switched)
        #expect(TVSwitchRules.report(after: .cancelledOnTV) == .declined)
        #expect(TVSwitchRules.report(after: .couldNotSwitch) == .declined)
        #expect(TVSwitchRules.report(after: .pinFailed) == nil)
    }

    /// The app's own wrong-PIN words for the target: upstream's, the household PIN's and an invalid entry's.
    private let wrongPinMessages = ["Incorrect PIN for main", "That isn't main's household PIN.", "Invalid PIN"]

    @Test
    func `the TV's failed PIN check reads as a wrong PIN, an unchecked one, or anything else`() {
        for message in wrongPinMessages {
            #expect(TVSwitchRules.pinFailure(message: message, wrongPinMessages: wrongPinMessages) == .wrongPin)
        }
        #expect(TVSwitchRules.pinFailure(message: HouseholdCopy.serverPinUnchecked, wrongPinMessages: wrongPinMessages) == .unchecked)

        // A wait on this TV, Homestead's own limit, or anything else: no prompt to ask again.
        for message in ["Too many attempts. Try again in 5 minutes.", HouseholdCopy.tooManyPins, "Unknown error"] {
            #expect(TVSwitchRules.pinFailure(message: message, wrongPinMessages: wrongPinMessages) == .other)
        }
    }

    @Test
    func `a wrong PIN on the TV asks again while Homestead waits for a PIN and no wait runs`() {
        // Controller ruling C9: as Who's Watching, the usual message, then the prompt again.
        #expect(TVSwitchRules.asksAgain(after: .wrongPin, state: .waitingForPin, isWaitRunning: false))
        #expect(TVSwitchRules.asksAgain(after: .unchecked, state: .waitingForPin, isWaitRunning: false))
    }

    @Test
    func `a lockout, a finished request or no answer leaves only the phone to finish`() {
        #expect(!TVSwitchRules.asksAgain(after: .wrongPin, state: .waitingForPin, isWaitRunning: true))
        #expect(!TVSwitchRules.asksAgain(after: .other, state: .waitingForPin, isWaitRunning: false))

        for state: TVSwitchState? in [.sent, .approved, .switched, .declined, .expired, nil] {
            #expect(!TVSwitchRules.asksAgain(after: .wrongPin, state: state, isWaitRunning: false))
        }
    }
}
