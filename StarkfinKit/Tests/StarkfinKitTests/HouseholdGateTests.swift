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

/// Fix round 1: one household PIN gate, the order of a household PIN change, the first profile, and a PIN
/// chosen while signing in.
struct HouseholdGateTests {

    private let main = HouseholdFixtures.mainID

    private func household() throws -> HouseholdRecord {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        return try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))
    }

    private func notYetHousehold(serverPin: Bool = false) throws -> HouseholdRecord {
        var record = try household()
        record.profiles = []
        record.main?.hasPin = serverPin
        return record
    }

    // MARK: - Which changes ask (C1)

    @Test
    func `a household main is asked for its PIN before every change to another profile`() {
        let asked: [ProfileChange] = [
            .deleteProfile, .makeFull, .makeRestricted, .setPin, .resetPin, .pinToLeaveOff,
            .setLockPin, .changeLockPin, .removeLockPin, .wrongPinLimitOff, .otherProtectedChange,
        ]
        for change in asked {
            #expect(HouseholdGateRules.needsManagerPin(change, managerIsHouseholdMain: true), "\(change)")
        }
    }

    @Test
    func `approving a Quick Connect code asks a household main for the household PIN (NER-1043)`() {
        // A child on a device signed in as the main could otherwise sign the main in elsewhere.
        #expect(HouseholdGateRules.needsManagerPin(.approveQuickConnect, managerIsHouseholdMain: true))
    }

    @Test
    func `approving a Quick Connect code asks nothing new of an account with no household`() {
        #expect(!HouseholdGateRules.needsManagerPin(.approveQuickConnect, managerIsHouseholdMain: false))
    }

    @Test
    func `changes that only add protection have their own check, or need none`() {
        #expect(!HouseholdGateRules.needsManagerPin(.pinToLeaveOn, managerIsHouseholdMain: true))
        #expect(!HouseholdGateRules.needsManagerPin(.wrongPinLimitOn, managerIsHouseholdMain: true))
    }

    @Test
    func `an ordinary Full profile is asked as before`() {
        let asked: Set<String> = [
            "deleteProfile", "makeFull", "changeLockPin", "removeLockPin", "wrongPinLimitOff", "otherProtectedChange",
            "signOutTakingOthers",
        ]
        for change in ProfileChange.allCases {
            #expect(
                HouseholdGateRules.needsManagerPin(change, managerIsHouseholdMain: false) == asked.contains("\(change)"),
                "\(change)"
            )
        }
    }

    @Test
    func `the server-first check fails closed unless this TV has a copy or the server skips the PIN`() {
        #expect(HouseholdGateRules.afterServerCheck(.server("1357"), hasLocalPin: false, serverSkipsPin: false) == .allow)
        #expect(HouseholdGateRules.afterServerCheck(.thisTV("1357"), hasLocalPin: true, serverSkipsPin: false) == .allow)
        #expect(HouseholdGateRules.afterServerCheck(.notAsked, hasLocalPin: false, serverSkipsPin: false) == .refuse)
        #expect(HouseholdGateRules.afterServerCheck(.notAsked, hasLocalPin: false, serverSkipsPin: true) == .allow)
        #expect(HouseholdGateRules.afterServerCheck(nil, hasLocalPin: true, serverSkipsPin: false) == .checkThisTV)
        #expect(HouseholdGateRules.afterServerCheck(nil, hasLocalPin: false, serverSkipsPin: false) == .refuse)
        #expect(HouseholdGateRules.afterServerCheck(nil, hasLocalPin: false, serverSkipsPin: true) == .allow)
    }

    // MARK: - The gate, in order

    private final class Log: @unchecked Sendable {
        var steps: [String] = []
    }

    private func gate(
        _ change: ProfileChange,
        householdMain: Bool,
        hasLocalPin: Bool = false,
        newPin: String? = nil,
        server: ConfirmedMainPin? = .server("1357"),
        log: Log
    ) async throws {
        try await HouseholdGateRules.confirm(
            change,
            managerIsHouseholdMain: householdMain,
            hasLocalPin: hasLocalPin,
            serverSkipsPin: false,
            prepare: { log.steps.append("prepare")
                return newPin
            },
            checkOnServer: { log.steps.append("server")
                return server
            },
            checkThisTV: { log.steps.append("thisTV") },
            checkOrdinary: { log.steps.append("ordinary") }
        )
    }

    @Test
    func `a household main sets a missing PIN first, which stands for the change`() async throws {
        let log = Log()
        try await gate(.resetPin, householdMain: true, newPin: "5813", log: log)
        #expect(log.steps == ["prepare"])
    }

    @Test
    func `a household main is checked on the server after the prepare step`() async throws {
        let log = Log()
        try await gate(.makeRestricted, householdMain: true, log: log)
        #expect(log.steps == ["prepare", "server"])
    }

    @Test
    func `a household main that the server can't check falls back to this TV's copy, or is refused`() async throws {
        let fallback = Log()
        try await gate(.setPin, householdMain: true, hasLocalPin: true, server: nil, log: fallback)
        #expect(fallback.steps == ["prepare", "server", "thisTV"])

        let refused = Log()
        await #expect(throws: HouseholdPinFailure(HouseholdCopy.serverPinUnchecked)) {
            try await gate(.setPin, householdMain: true, hasLocalPin: false, server: nil, log: refused)
        }
    }

    @Test
    func `an ordinary profile runs its own check only when the change needs one`() async throws {
        let reset = Log()
        try await gate(.resetPin, householdMain: false, log: reset)
        #expect(reset.steps.isEmpty)

        let delete = Log()
        try await gate(.deleteProfile, householdMain: false, log: delete)
        #expect(delete.steps == ["ordinary"])
    }

    // MARK: - Signing out (owner TV test 16 Nov)

    private func signOut(
        _ change: ProfileChange = .signOut,
        householdMain: Bool,
        householdHasPin: Bool,
        hasLocalPin: Bool = false,
        serverSkipsPin: Bool = false,
        server: ConfirmedMainPin? = .server("1357"),
        log: Log
    ) async throws {
        try await HouseholdGateRules.confirm(
            change,
            managerIsHouseholdMain: householdMain,
            hasLocalPin: hasLocalPin,
            serverSkipsPin: serverSkipsPin,
            householdHasPin: householdHasPin,
            prepare: { log.steps.append("prepare")
                return "9753"
            },
            checkOnServer: { log.steps.append("server")
                return server
            },
            checkThisTV: { log.steps.append("thisTV") },
            checkOrdinary: { log.steps.append("ordinary") }
        )
    }

    @Test
    func `signing out asks only a household main`() {
        #expect(HouseholdGateRules.needsManagerPin(.signOut, managerIsHouseholdMain: true))
        #expect(!HouseholdGateRules.needsManagerPin(.signOut, managerIsHouseholdMain: false))
    }

    @Test
    func `a household main with a household PIN gives it on the server before signing out, with no prepare step`() async throws {
        let log = Log()
        try await signOut(householdMain: true, householdHasPin: true, log: log)
        #expect(log.steps == ["server"])
    }

    @Test
    func `a household main with no household PIN signs out without one: none is set first`() async throws {
        let log = Log()
        try await signOut(householdMain: true, householdHasPin: false, log: log)
        #expect(log.steps.isEmpty)
    }

    @Test
    func `signing out a household main the server can't check falls back to this TV's copy, or is refused`() async throws {
        let fallback = Log()
        try await signOut(householdMain: true, householdHasPin: true, hasLocalPin: true, server: nil, log: fallback)
        #expect(fallback.steps == ["server", "thisTV"])

        let refused = Log()
        await #expect(throws: HouseholdPinFailure(HouseholdCopy.serverPinUnchecked)) {
            try await signOut(householdMain: true, householdHasPin: true, hasLocalPin: false, server: nil, log: refused)
        }
    }

    @Test
    func `signing out with nothing asked by the server is refused, unless the server skips the PIN`() async throws {
        let refused = Log()
        await #expect(throws: HouseholdPinFailure(HouseholdCopy.serverPinUnchecked)) {
            try await signOut(householdMain: true, householdHasPin: true, server: .notAsked, log: refused)
        }

        let skipped = Log()
        try await signOut(householdMain: true, householdHasPin: true, serverSkipsPin: true, server: .notAsked, log: skipped)
        #expect(skipped.steps == ["server"])

        let unreachable = Log()
        try await signOut(householdMain: true, householdHasPin: true, serverSkipsPin: true, server: nil, log: unreachable)
        #expect(unreachable.steps == ["server"])
    }

    @Test
    func `an ordinary profile signs out without a PIN, as Switch user does`() async throws {
        let log = Log()
        try await signOut(householdMain: false, householdHasPin: false, log: log)
        #expect(log.steps.isEmpty)

        let withPin = Log()
        try await signOut(householdMain: false, householdHasPin: true, hasLocalPin: true, log: withPin)
        #expect(withPin.steps.isEmpty)
    }

    // MARK: - Signing out with others leaving too (fix round 2, R1)

    @Test
    func `signing out with others asks every profile, as Delete does`() {
        #expect(HouseholdGateRules.needsManagerPin(.signOutTakingOthers, managerIsHouseholdMain: true))
        #expect(HouseholdGateRules.needsManagerPin(.signOutTakingOthers, managerIsHouseholdMain: false))
    }

    @Test
    func `a household main with a household PIN gives it to sign out with others, with no prepare step`() async throws {
        let log = Log()
        try await signOut(.signOutTakingOthers, householdMain: true, householdHasPin: true, log: log)
        #expect(log.steps == ["server"])
    }

    @Test
    func `a household main with no household PIN is never made to set one to sign out with others`() async throws {
        let log = Log()
        try await signOut(.signOutTakingOthers, householdMain: true, householdHasPin: false, log: log)
        #expect(log.steps.isEmpty)
    }

    @Test
    func `a household main with no household PIN gives its own PIN on this TV, when it has one`() async throws {
        let log = Log()
        try await signOut(.signOutTakingOthers, householdMain: true, householdHasPin: false, hasLocalPin: true, log: log)
        #expect(log.steps == ["thisTV"])
    }

    @Test
    func `an ordinary Full profile gives its own PIN to sign out with others`() async throws {
        let log = Log()
        try await signOut(.signOutTakingOthers, householdMain: false, householdHasPin: false, log: log)
        #expect(log.steps == ["ordinary"])
    }

    @Test
    func `other changes still set a missing household PIN first`() async throws {
        let log = Log()
        try await HouseholdGateRules.confirm(
            .deleteProfile,
            managerIsHouseholdMain: true,
            hasLocalPin: false,
            serverSkipsPin: false,
            householdHasPin: false,
            prepare: { log.steps.append("prepare")
                return "9753"
            },
            checkOnServer: { log.steps.append("server")
                return .server("9753")
            },
            checkThisTV: { log.steps.append("thisTV") },
            checkOrdinary: { log.steps.append("ordinary") }
        )
        #expect(log.steps == ["prepare"])
    }

    @Test
    func `a household main's own page offers no PIN actions on another profile's page`() {
        #expect(HouseholdGateRules.managedPinActions(type: .restricted, hasPin: true, targetIsHouseholdMain: true).isEmpty)
        #expect(HouseholdGateRules.managedPinActions(type: .full, hasPin: true, targetIsHouseholdMain: true).isEmpty)
        #expect(HouseholdGateRules.managedPinActions(type: .restricted, hasPin: true, targetIsHouseholdMain: false) == [.change, .reset])
    }

    // MARK: - Changing the household PIN, in order (M1, M6)

    @Test
    func `the route: Homestead first for a household main, refused when its sign-in is refused, this TV for others`() throws {
        #expect(try HouseholdPinSyncRules.route(record: household(), isAdministrator: false, isHouseholdProfile: false) == .homesteadFirst)

        var refused = try household()
        refused.mainSignInRefused = true
        #expect(HouseholdPinSyncRules.route(record: refused, isAdministrator: false, isHouseholdProfile: false) == .refuse)

        #expect(HouseholdPinSyncRules.route(record: nil, isAdministrator: false, isHouseholdProfile: false) == .thisTVOnly)
        #expect(try HouseholdPinSyncRules
            .route(record: notYetHousehold(), isAdministrator: false, isHouseholdProfile: false) == .thisTVOnly)
        #expect(try HouseholdPinSyncRules.route(record: household(), isAdministrator: true, isHouseholdProfile: false) == .thisTVOnly)
    }

    private func change(
        route: HouseholdPinChangeRoute,
        confirmed: ConfirmedMainPin = .server("1357"),
        answers: [HouseholdPinChangeAnswer],
        log: Log
    ) async throws {
        var answers = answers
        try await HouseholdPinSyncRules.perform(
            route: route,
            confirmed: confirmed,
            mainName: "Family",
            send: { current in
                log.steps.append("send(\(current ?? "confirmed"))")
                return answers.removeFirst()
            },
            askCurrentPin: { log.steps.append("ask")
                return "2468"
            },
            applyOnThisTV: { log.steps.append("thisTV") }
        )
    }

    @Test
    func `this TV's copy changes only after Homestead accepts`() async throws {
        let log = Log()
        try await change(route: .homesteadFirst, answers: [.accepted], log: log)
        #expect(log.steps == ["send(confirmed)", "thisTV"])
    }

    @Test
    func `no answer or a refusal changes nothing here`() async throws {
        let unreachable = Log()
        await #expect(throws: HouseholdPinFailure(HouseholdCopy.householdPinNotChanged)) {
            try await change(route: .homesteadFirst, answers: [.unreachable], log: unreachable)
        }
        #expect(unreachable.steps == ["send(confirmed)"])

        let refused = Log()
        await #expect(throws: HouseholdPinFailure(HouseholdCopy.tooManyPins)) {
            try await change(route: .homesteadFirst, answers: [.refused(status: 429, body: nil)], log: refused)
        }
        #expect(refused.steps == ["send(confirmed)"])
    }

    @Test
    func `a server-confirmed PIN that's refused isn't asked again`() async throws {
        let log = Log()
        await #expect(throws: HouseholdPinFailure("That isn't Family's household PIN.")) {
            try await change(route: .homesteadFirst, answers: [.refused(status: 400, body: "Invalid master PIN")], log: log)
        }
        #expect(log.steps == ["send(confirmed)"])
    }

    @Test
    func `a PIN confirmed only on this TV asks for the current household PIN once, then goes on`() async throws {
        let log = Log()
        try await change(
            route: .homesteadFirst,
            confirmed: .thisTV("1111"),
            answers: [.refused(status: 400, body: "Invalid master PIN"), .accepted],
            log: log
        )
        #expect(log.steps == ["send(confirmed)", "ask", "send(2468)", "thisTV"])
    }

    @Test
    func `an ordinary account changes this TV only, and a refused household main changes nothing`() async throws {
        let ordinary = Log()
        try await change(route: .thisTVOnly, answers: [], log: ordinary)
        #expect(ordinary.steps == ["thisTV"])

        let refused = Log()
        await #expect(throws: HouseholdPinFailure.self) {
            try await change(route: .refuse, answers: [], log: refused)
        }
        #expect(refused.steps.isEmpty)
    }

    // MARK: - The first household profile (I2)

    private func first(_ record: HouseholdRecord?, local: Bool = false, isAdministrator: Bool = false) -> FirstProfilePinStep {
        HouseholdOpenPinRules.firstProfilePinStep(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: false,
            hasLocalPin: local
        )
    }

    @Test
    func `the first profile puts the household PIN on Homestead before it's created`() throws {
        #expect(try first(notYetHousehold()) == .setHouseholdPin)
        #expect(try first(notYetHousehold(), local: true) == .sendThisTVPinFirst)
        #expect(try first(notYetHousehold(serverPin: true)) == .askServerPin)
        #expect(try first(notYetHousehold(serverPin: true), local: true) == .askServerPin)
    }

    @Test
    func `a household that already has profiles, an administrator or no Homestead is as before`() throws {
        #expect(try first(household()) == .asBefore)
        #expect(try first(notYetHousehold(), isAdministrator: true) == .asBefore)
        #expect(first(nil) == .asBefore)
        #expect(first(HouseholdRecord(homestead: .absent, main: nil, profiles: [])) == .asBefore)
    }

    // MARK: - A PIN chosen while signing in (I3)

    @Test
    func `a PIN chosen while signing in keeps opening the account, as an ordinary account's own PIN does`() {
        #expect(HouseholdOpenPinRules.atSignIn(pinChosen: true) == OpenPinSwitch(isOn: true, questionAsked: true))
        #expect(HouseholdOpenPinRules.atSignIn(pinChosen: false) == OpenPinSwitch(isOn: false, questionAsked: false))
    }

    @Test
    func `a household main drops a PIN chosen while signing in, and is asked the question instead`() {
        #expect(HouseholdOpenPinRules.dropsSignInPin(isHouseholdMain: true, pinChosenAtSignIn: true))
        #expect(!HouseholdOpenPinRules.dropsSignInPin(isHouseholdMain: false, pinChosenAtSignIn: true))
        #expect(!HouseholdOpenPinRules.dropsSignInPin(isHouseholdMain: true, pinChosenAtSignIn: false))
    }
}
