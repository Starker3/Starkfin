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

struct HouseholdMainPinRulesTests {

    private let main = HouseholdFixtures.mainID

    /// The staging household: the main has a PIN, and three profiles.
    private func household() throws -> HouseholdRecord {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        return try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))
    }

    private func serverMain(
        _ record: HouseholdRecord?,
        isAdministrator: Bool = false,
        isHouseholdProfile: Bool = false
    ) -> HouseholdMember? {
        HouseholdMainPinRules.serverPinMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile)
    }

    // MARK: - Whose PIN follows the server

    @Test
    func `a household main's own PIN is checked on the server`() throws {
        let record = try household()

        #expect(serverMain(record)?.id == main)
    }

    @Test
    func `nothing changes without Homestead, for an ordinary account, an administrator or a household profile`() throws {
        var absent = try household()
        absent.homestead = .absent
        #expect(serverMain(absent) == nil)

        var refused = try household()
        refused.mainSignInRefused = true
        #expect(serverMain(refused) == nil)

        var noProfiles = try household()
        noProfiles.profiles = []
        #expect(serverMain(noProfiles) == nil)

        #expect(serverMain(HouseholdRecord(homestead: .present, main: nil, profiles: [])) == nil)
        #expect(serverMain(nil) == nil)
        #expect(try serverMain(household(), isAdministrator: true) == nil)
        #expect(try serverMain(household(), isHouseholdProfile: true) == nil)
    }

    @Test
    func `a main without a PIN on the server, or one skipped on the local network, is checked on this TV`() throws {
        var noPin = try household()
        noPin.main?.hasPin = false
        noPin.main?.requiresPin = false
        #expect(serverMain(noPin) == nil)

        // With the skip on, verify-pin takes any digits, which must never become the PIN on this TV.
        var bypass = try household()
        bypass.main?.bypassPinOnLocalNetwork = true
        #expect(serverMain(bypass) == nil)
    }

    @Test
    func `a household main's record is refreshed before its PIN is asked, whatever the cache says about the PIN`() throws {
        // I3: a PIN added on the web, or LAN bypass turned on, shows only after a refresh.
        var noPin = try household()
        noPin.main?.hasPin = false
        #expect(HouseholdMainPinRules.isHouseholdMain(record: noPin, isAdministrator: false, isHouseholdProfile: false))

        var bypass = try household()
        bypass.main?.bypassPinOnLocalNetwork = true
        #expect(HouseholdMainPinRules.isHouseholdMain(record: bypass, isAdministrator: false, isHouseholdProfile: false))

        #expect(!HouseholdMainPinRules.isHouseholdMain(record: nil, isAdministrator: false, isHouseholdProfile: false))
        #expect(try !HouseholdMainPinRules.isHouseholdMain(record: household(), isAdministrator: true, isHouseholdProfile: false))
        #expect(try !HouseholdMainPinRules.isHouseholdMain(record: household(), isAdministrator: false, isHouseholdProfile: true))
    }

    // MARK: - The server's answer

    @Test
    func `a match is allowed and replaces a different PIN on this TV`() {
        #expect(HouseholdMainPinRules.outcome(of: .match, entry: "1234", storedPin: "1234") == .allow(storesPin: false))
        #expect(HouseholdMainPinRules.outcome(of: .match, entry: "1234", storedPin: "9876") == .allow(storesPin: true))
        // Added on the web while this TV had none: stored at the first match.
        #expect(HouseholdMainPinRules.outcome(of: .match, entry: "1234", storedPin: nil) == .allow(storesPin: true))
    }

    @Test
    func `a wrong PIN or too many is never checked on this TV`() {
        // Even when it's the PIN on this TV: the server's PIN has changed.
        #expect(HouseholdMainPinRules.outcome(of: .wrong, entry: "1234", storedPin: "1234") == .wrong)
        #expect(HouseholdMainPinRules.outcome(of: .tooMany, entry: "1234", storedPin: "1234") == .tooMany)
    }

    // MARK: - The miss counted before asking (NER-977)

    @Test
    func `only a wrong PIN keeps the miss counted before the server was asked`() {
        #expect(HouseholdMainPinRules.keepsCountedMiss(.wrong))

        // Homestead's own limit said nothing about the PIN: its limit stops guessing while it's on.
        #expect(!HouseholdMainPinRules.keepsCountedMiss(.tooMany))
        // No answer: the PIN on this TV counts for itself, or nothing was checked.
        #expect(!HouseholdMainPinRules.keepsCountedMiss(.checkStoredPin))
        #expect(!HouseholdMainPinRules.keepsCountedMiss(.unchecked))
        // A match clears the count anyway.
        #expect(!HouseholdMainPinRules.keepsCountedMiss(.allow(storesPin: false)))
        #expect(!HouseholdMainPinRules.keepsCountedMiss(.allow(storesPin: true)))
    }

    @Test
    func `Homestead's limit on the right PIN after the app's wait doesn't make the wait grow`() {
        // Five wrong PINs: the app's 30 s wait.
        let start = Date(timeIntervalSince1970: 1_000_000)
        var attempts = PinAttempts()
        for _ in 0 ..< PinLockout.freeAttempts {
            attempts = PinLockout.recordingFailure(attempts, now: start)
        }
        #expect(PinLockout.remainingWait(attempts, now: start) == 30)

        // After it, the right PIN, counted before asking (N1); Homestead's limit is still on and answers 429.
        // Every count goes through storage, as in the app (`StarkfinPinLimit.recordMiss`, fix round 1, C1).
        let later = start.addingTimeInterval(31)
        let before = PinAttempts(stored: attempts.stored)
        let current = PinAttempts(stored: PinLockout.recordingFailure(before, now: later).stored)
        let recorded = PinAttempts(stored: current.stored)
        let outcome = HouseholdMainPinRules.outcome(of: .tooMany, entry: "1234", storedPin: "1234")

        #expect(!HouseholdMainPinRules.keepsCountedMiss(outcome))
        let afterAnswer = PinLockout.takingBackFailure(current: current, recorded: recorded, before: before)

        // No new wait, and the next miss still waits 2 minutes, not 10.
        #expect(afterAnswer == before)
        #expect(PinLockout.remainingWait(afterAnswer, now: later) == nil)
        #expect(PinLockout.remainingWait(PinLockout.recordingFailure(afterAnswer, now: later), now: later) == 120)
    }

    @Test
    func `no answer falls back to the PIN on this TV, and fails closed without one`() {
        #expect(HouseholdMainPinRules.outcome(of: .unreachable, entry: "1234", storedPin: "1234") == .checkStoredPin)
        #expect(HouseholdMainPinRules.outcome(of: .refused, entry: "1234", storedPin: "9876") == .checkStoredPin)
        #expect(HouseholdMainPinRules.outcome(of: .unreachable, entry: "1234", storedPin: nil) == .unchecked)
        #expect(HouseholdMainPinRules.outcome(of: .refused, entry: "1234", storedPin: nil) == .unchecked)
    }

    @Test
    func `no answer with a PIN on this TV the server can't hold is unchecked, so it isn't counted`() {
        // M5: the entry is 4 digits, so a leftover 6-digit PIN here could never match it.
        #expect(HouseholdMainPinRules.outcome(of: .unreachable, entry: "1234", storedPin: "123456") == .unchecked)
        #expect(HouseholdMainPinRules.outcome(of: .refused, entry: "1234", storedPin: "123456") == .unchecked)
    }

    @Test
    func `a PIN on this TV the server calls wrong is out of date`() {
        // I2: the web PIN changed; this copy must not open the account offline.
        #expect(HouseholdMainPinRules.storedPinIsOutdated(after: .wrong, entry: "1234", storedPin: "1234"))
        #expect(!HouseholdMainPinRules.storedPinIsOutdated(after: .wrong, entry: "1234", storedPin: "9876"))
        #expect(!HouseholdMainPinRules.storedPinIsOutdated(after: .wrong, entry: "1234", storedPin: nil))
        for check in [HouseholdOwnPinCheck.match, .tooMany, .refused, .unreachable] {
            #expect(!HouseholdMainPinRules.storedPinIsOutdated(after: check, entry: "1234", storedPin: "1234"))
        }
    }

    // MARK: - A PIN removed on the web

    private func removes(
        previous: HouseholdRecord?,
        _ record: HouseholdRecord?,
        isAdministrator: Bool = false,
        isHouseholdProfile: Bool = false,
        hasStoredPin: Bool = true
    ) -> Bool {
        HouseholdMainPinRules.removesStoredPin(
            previous: previous,
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile,
            hasStoredPin: hasStoredPin
        )
    }

    private func withoutPin(_ record: HouseholdRecord) -> HouseholdRecord {
        var record = record
        record.main?.hasPin = false
        record.main?.requiresPin = false
        return record
    }

    @Test
    func `a PIN removed on the web is removed from this TV at the refresh`() throws {
        let hadPin = try household()
        let removed = withoutPin(hadPin)

        #expect(removes(previous: hadPin, removed))
        #expect(!removes(previous: hadPin, removed, hasStoredPin: false))
        #expect(!removes(previous: hadPin, hadPin))
    }

    @Test
    func `a PIN this TV never gave the server isn't removed`() throws {
        // A leftover 6-digit PIN, or a sync that failed: the server never had it, so nothing was removed there.
        let neverHad = try withoutPin(household())

        #expect(!removes(previous: neverHad, neverHad))
        #expect(!removes(previous: nil, neverHad))
    }

    @Test
    func `a PIN only skipped on the local network isn't removed`() throws {
        let hadPin = try household()
        var skipped = hadPin
        skipped.main?.requiresPin = false
        skipped.main?.bypassPinOnLocalNetwork = true

        #expect(!removes(previous: hadPin, skipped))
    }

    @Test
    func `nothing is removed without a household main`() throws {
        let hadPin = try household()
        let removed = withoutPin(hadPin)

        var absent = removed
        absent.homestead = .absent
        var refused = removed
        refused.mainSignInRefused = true
        var noProfiles = removed
        noProfiles.profiles = []

        for record in [absent, refused, noProfiles] {
            #expect(!removes(previous: hadPin, record))
        }
        #expect(!removes(previous: hadPin, removed, isAdministrator: true))
        #expect(!removes(previous: hadPin, removed, isHouseholdProfile: true))
        #expect(!removes(previous: hadPin, nil))
    }

    // MARK: - The unlock prompt

    @Test
    func `in the unlock prompt a 4-digit main PIN is checked on the server first, any other stays on this TV`() {
        #expect(HouseholdMainPinRules.isServerFirstLockPin("1234"))
        #expect(!HouseholdMainPinRules.isServerFirstLockPin("123456"))
        #expect(!HouseholdMainPinRules.isServerFirstLockPin(""))
    }

    // MARK: - An out-of-date PIN and the profile lock (fix round 2, N1)

    @Test
    func `a PIN marked out of date never unlocks the lock on this TV`() {
        #expect(HouseholdMainPinRules.unlocksLocally(isOutdated: false))
        #expect(!HouseholdMainPinRules.unlocksLocally(isOutdated: true))
    }

    @Test
    func `a PIN marked out of date is a way out only while the server can check the main`() {
        #expect(HouseholdMainPinRules.countsAsWayOut(hasPin: true, isOutdated: false, followsServer: false))
        #expect(HouseholdMainPinRules.countsAsWayOut(hasPin: true, isOutdated: false, followsServer: true))
        // Its server PIN still unlocks, so the lock can still be undone.
        #expect(HouseholdMainPinRules.countsAsWayOut(hasPin: true, isOutdated: true, followsServer: true))
        // Refused sign-in, LAN bypass or no longer a household: nothing can check it, so it's no way out and
        // the lock ends rather than leaving the TV stuck (R3, P3).
        #expect(!HouseholdMainPinRules.countsAsWayOut(hasPin: true, isOutdated: true, followsServer: false))
        #expect(!HouseholdMainPinRules.countsAsWayOut(hasPin: false, isOutdated: false, followsServer: true))
    }

    // MARK: - The main's lock badge

    private func asks(
        _ record: HouseholdRecord?,
        local: Bool = false,
        isAdministrator: Bool = false,
        isHouseholdProfile: Bool = false
    ) -> Bool? {
        HouseholdMainPinRules.asksOwnPin(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile,
            hasLocalPin: local
        )
    }

    @Test
    func `a main with a PIN on the server asks for it, with or without a copy on this TV`() throws {
        #expect(try asks(household()) == true)
        #expect(try asks(household(), local: true) == true)
    }

    @Test
    func `a main whose PIN was removed on the web asks only for a copy on this TV`() throws {
        var record = try household()
        record.main?.hasPin = false
        record.main?.requiresPin = false

        #expect(asks(record) == false)
        #expect(asks(record, local: true) == true)
    }

    @Test
    func `a main with LAN bypass on asks only for a copy on this TV`() throws {
        var record = try household()
        record.main?.bypassPinOnLocalNetwork = true

        #expect(asks(record) == false)
        #expect(asks(record, local: true) == true)
    }

    @Test
    func `the badge rule says nothing for an ordinary account, an administrator, a household profile or a refused sign-in`() throws {
        #expect(asks(nil, local: true) == nil)
        #expect(try asks(household(), local: true, isAdministrator: true) == nil)
        #expect(try asks(household(), local: true, isHouseholdProfile: true) == nil)

        var absent = try household()
        absent.homestead = .absent
        #expect(asks(absent, local: true) == nil)

        var refused = try household()
        refused.mainSignInRefused = true
        #expect(asks(refused, local: true) == nil)
    }
}
