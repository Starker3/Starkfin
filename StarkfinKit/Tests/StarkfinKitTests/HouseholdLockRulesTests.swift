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

struct HouseholdLockRulesTests {

    private let main = HouseholdFixtures.mainID
    private let kids = HouseholdFixtures.kidsID
    private let teen = HouseholdFixtures.teenID
    private let tween = HouseholdFixtures.tweenID

    private func household() throws -> HouseholdRecord {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        return try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))
    }

    /// Kids (PIN) and Teen (no PIN) are Full; Tween (PIN) is Restricted.
    private var types: [String: ProfileType] {
        [kids: .full, teen: .full, tween: .restricted]
    }

    // MARK: - Way outs (spec 5)

    @Test
    func `a Full household profile with a PIN is a way out while its main sign-in is here`() throws {
        let records = try [main: household()]

        #expect(HouseholdLockRules.serverPinWayOuts(records: records, types: types, mainsWithSignIn: [main])
            == [ServerPinWayOut(profileID: kids, mainID: main)])
        #expect(HouseholdLockRules.serverPinWayOuts(records: records, types: types, mainsWithSignIn: []).isEmpty)
    }

    @Test
    func `no way out while the main sign-in is refused or Homestead is missing`() throws {
        var refused = try household()
        refused.mainSignInRefused = true
        #expect(HouseholdLockRules.serverPinWayOuts(records: [main: refused], types: types, mainsWithSignIn: [main]).isEmpty)

        var absent = try household()
        absent.homestead = .absent
        #expect(HouseholdLockRules.serverPinWayOuts(records: [main: absent], types: types, mainsWithSignIn: [main]).isEmpty)
    }

    @Test
    func `a Full profile whose PIN Homestead skips on the local network is never a way out`() throws {
        // Part 2 review I1: `/verify-pin` answers 200 to any digits for it on the LAN.
        var record = try household()
        record.profiles[0].bypassPinOnLocalNetwork = true
        record.profiles[0].requiresPin = false

        #expect(HouseholdLockRules.serverPinWayOuts(records: [main: record], types: types, mainsWithSignIn: [main]).isEmpty)
        #expect(HouseholdLockRules.wayOutsLeaving(with: record, types: types).isEmpty)
        // Off the LAN Homestead asks for it (RequiresPin true), but it still isn't a way out.
        record.profiles[0].requiresPin = true
        #expect(HouseholdLockRules.serverPinWayOuts(records: [main: record], types: types, mainsWithSignIn: [main]).isEmpty)
    }

    @Test
    func `turning on the LAN skip for a Full profile removes its way out`() throws {
        let previous = try household()
        var skipped = previous
        skipped.profiles[0].bypassPinOnLocalNetwork = true
        skipped.profiles[0].requiresPin = false

        #expect(HouseholdLockRules.removedWayOuts(previous: previous, current: skipped, types: types)
            == [.profilePin(ProfileSummary(id: kids, type: .full, hasPin: true))])
        // Already skipped before: it wasn't a way out, so nothing is removed when it's deleted.
        var deleted = skipped
        deleted.profiles.removeAll { $0.id == kids }
        #expect(HouseholdLockRules.removedWayOuts(previous: skipped, current: deleted, types: types).isEmpty)
    }

    @Test
    func `types are looked up by the normalised id, whatever form Homestead's id takes`() throws {
        var record = try household()
        let dashed = "22222222-2222-2222-2222-222222222222".uppercased()
        record.profiles[0].id = dashed
        let types = [HouseholdRules.normalizedID(dashed): ProfileType.full]

        #expect(HouseholdLockRules.serverPinWayOuts(records: [main: record], types: types, mainsWithSignIn: [main])
            == [ServerPinWayOut(profileID: dashed, mainID: main)])
        #expect(HouseholdLockRules.wayOutsLeaving(with: record, types: types)
            == [.profileDeleted(ProfileSummary(id: dashed, type: .full, hasPin: true))])

        var pinRemoved = record
        pinRemoved.profiles[0].hasPin = false
        #expect(HouseholdLockRules.removedWayOuts(previous: record, current: pinRemoved, types: types)
            == [.profilePin(ProfileSummary(id: dashed, type: .full, hasPin: true))])
    }

    @Test
    func `a server way out lets a lock start`() {
        let mia = ProfileSummary(id: "mia", type: .restricted)
        let wayOut = [ServerPinWayOut(profileID: kids, mainID: main)]

        #expect(!HouseholdLockRules.canLock(hasLockPin: false, profiles: [mia], serverPinWayOuts: []))
        #expect(HouseholdLockRules.canLock(hasLockPin: false, profiles: [mia], serverPinWayOuts: wayOut))

        #expect(HouseholdLockRules.lockAfterSignIn(
            of: mia,
            current: nil,
            pinToLeave: ["mia"],
            hasLockPin: false,
            profiles: [mia],
            serverPinWayOuts: wayOut
        ) == ProfileLock(profileID: "mia", kind: .perProfile))
        #expect(HouseholdLockRules.lockAfterSignIn(
            of: mia,
            current: nil,
            pinToLeave: ["mia"],
            hasLockPin: false,
            profiles: [mia],
            serverPinWayOuts: []
        ) == nil)

        #expect(HouseholdLockRules.oneOffLock(to: mia, hasLockPin: false, profiles: [mia], serverPinWayOuts: wayOut)
            == ProfileLock(profileID: "mia", kind: .oneOff))
    }

    // MARK: - The unlock prompt

    @Test
    func `server PINs are 4 digits, and a leftover longer local PIN sets the length`() {
        #expect(HouseholdLockRules.maxEntryLength(localCandidates: ["1234"], hasServerCandidates: false) == 4)
        #expect(HouseholdLockRules.maxEntryLength(localCandidates: [], hasServerCandidates: true) == 4)
        #expect(HouseholdLockRules.maxEntryLength(localCandidates: ["1234"], hasServerCandidates: true) == 4)
        #expect(HouseholdLockRules.maxEntryLength(localCandidates: ["123456"], hasServerCandidates: true) == 6)
        #expect(HouseholdLockRules.maxEntryLength(localCandidates: ["123456"], hasServerCandidates: false) == 6)
        #expect(HouseholdLockRules.maxEntryLength(localCandidates: [], hasServerCandidates: false) == nil)
    }

    @Test
    func `without server PINs the prompt submits at the longest local PIN`() {
        let local = ["1234"]

        #expect(HouseholdLockRules.unlockEntryStep("12", localCandidates: local, hasServerCandidates: false) == .keepTyping)
        #expect(HouseholdLockRules.unlockEntryStep("1234", localCandidates: local, hasServerCandidates: false) == .submit)
        #expect(HouseholdLockRules.unlockEntryStep("4321", localCandidates: local, hasServerCandidates: false) == .submit)
        #expect(HouseholdLockRules.unlockSubmission("1234", localCandidates: local, hasServerCandidates: false) == .unlocked)
        #expect(HouseholdLockRules.unlockSubmission("4321", localCandidates: local, hasServerCandidates: false) == .wrong)
        // Never the server without server PINs.
        #expect(HouseholdLockRules.unlockSubmission("432156", localCandidates: local, hasServerCandidates: false) == .wrong)
    }

    @Test
    func `with server PINs and 4-digit local PINs the 4th digit submits`() {
        // Owner, 15 Nov: every PIN is 4 digits, so the prompt submits at 4 (Part 2 review C1 still holds:
        // nothing is matched before then).
        let local = ["1234"]
        for entry in ["1", "12", "123"] {
            #expect(HouseholdLockRules.unlockEntryStep(entry, localCandidates: local, hasServerCandidates: true) == .keepTyping)
            #expect(HouseholdLockRules.unlockEntryStep(entry, localCandidates: [], hasServerCandidates: true) == .keepTyping)
        }
        #expect(HouseholdLockRules.unlockEntryStep("1234", localCandidates: local, hasServerCandidates: true) == .submit)
        #expect(HouseholdLockRules.unlockEntryStep("4321", localCandidates: local, hasServerCandidates: true) == .submit)
        #expect(HouseholdLockRules.unlockEntryStep("4321", localCandidates: [], hasServerCandidates: true) == .submit)
    }

    @Test
    func `with a leftover 6-digit local PIN nothing unlocks before submit`() {
        // Part 2 review C1: a 4-digit PIN mustn't unlock on its 4th digit while a longer one is possible.
        let local = ["1234", "654321"]
        for entry in ["1", "12", "123", "1234", "4321", "12345", "43215"] {
            #expect(HouseholdLockRules.unlockEntryStep(entry, localCandidates: local, hasServerCandidates: true) == .keepTyping)
        }
        #expect(HouseholdLockRules.unlockEntryStep("432156", localCandidates: local, hasServerCandidates: true) == .submit)
        #expect(HouseholdLockRules.unlockEntryStep("654321", localCandidates: local, hasServerCandidates: true) == .submit)
    }

    @Test
    func `a submitted entry is checked on this TV first, then 4 digits on the server`() {
        let local = ["1234"]

        #expect(HouseholdLockRules.unlockSubmission("1234", localCandidates: local, hasServerCandidates: true) == .unlocked)
        #expect(HouseholdLockRules.unlockSubmission("4321", localCandidates: local, hasServerCandidates: true) == .checkServer)
        #expect(HouseholdLockRules.unlockSubmission("4321", localCandidates: [], hasServerCandidates: true) == .checkServer)

        // A leftover 6-digit local PIN: it unlocks at its length, Done after 4 asks the server, and 5 or 6
        // digits that miss it are one wrong PIN.
        let leftover = ["654321"]
        #expect(HouseholdLockRules.unlockSubmission("654321", localCandidates: leftover, hasServerCandidates: true) == .unlocked)
        #expect(HouseholdLockRules.unlockSubmission("4321", localCandidates: leftover, hasServerCandidates: true) == .checkServer)
        #expect(HouseholdLockRules.unlockSubmission("43215", localCandidates: leftover, hasServerCandidates: true) == .wrong)
        #expect(HouseholdLockRules.unlockSubmission("432156", localCandidates: leftover, hasServerCandidates: true) == .wrong)

        // P1: Done with fewer than 4 digits never reaches the server and isn't counted.
        #expect(HouseholdLockRules.unlockSubmission("123", localCandidates: local, hasServerCandidates: true) == .tooShort)
        #expect(HouseholdLockRules.unlockSubmission("", localCandidates: [], hasServerCandidates: true) == .tooShort)

        // An older 8-digit local PIN: the server only ever gets 4 digits.
        #expect(HouseholdLockRules.unlockSubmission("12345678", localCandidates: ["87654321"], hasServerCandidates: true) == .wrong)

        #expect(HouseholdLockRules.checksServer("1357"))
        #expect(!HouseholdLockRules.checksServer("13579"))
        #expect(!HouseholdLockRules.checksServer("135790"))
        #expect(!HouseholdLockRules.checksServer("135"))
    }

    // MARK: - A way out going (spec 5: "PIN to leave turns off")

    @Test
    func `a Full profile's PIN removed or the profile deleted elsewhere removes a way out`() throws {
        let previous = try household()

        var pinRemoved = previous
        pinRemoved.profiles[0].hasPin = false
        pinRemoved.profiles[2].hasPin = false
        #expect(HouseholdLockRules.removedWayOuts(previous: previous, current: pinRemoved, types: types)
            == [.profilePin(ProfileSummary(id: kids, type: .full, hasPin: true))])

        var deleted = previous
        deleted.profiles.removeAll { $0.id == kids }
        let removals = HouseholdLockRules.removedWayOuts(previous: previous, current: deleted, types: types)
        #expect(removals == [.profileDeleted(ProfileSummary(id: kids, type: .full, hasPin: true))])
        #expect(removals.allSatisfy(ProfileLockRules.turnsOffPinToLeave))

        #expect(HouseholdLockRules.removedWayOuts(previous: previous, current: previous, types: types).isEmpty)
    }

    @Test
    func `a PIN removed while the previous record was refused or absent still removes a way out`() throws {
        // Part 2 review I3: /list answered 401 (or 404), the PIN was removed on the web, then the main
        // signed in again. The kept record still holds the last accepted profiles.
        let accepted = try household()
        var pinRemoved = accepted
        pinRemoved.profiles[0].hasPin = false
        let removal = [PinRemoval.profilePin(ProfileSummary(id: kids, type: .full, hasPin: true))]

        var refused = accepted
        refused.mainSignInRefused = true
        #expect(HouseholdLockRules.removedWayOuts(previous: refused, current: pinRemoved, types: types) == removal)

        let absent = try #require(HouseholdRules.record(after: .status(404), accountID: main, previous: accepted))
        #expect(HouseholdLockRules.removedWayOuts(previous: absent, current: pinRemoved, types: types) == removal)

        // Nothing changed across the gap: nothing is reported.
        #expect(HouseholdLockRules.removedWayOuts(previous: refused, current: accepted, types: types).isEmpty)
        #expect(HouseholdLockRules.removedWayOuts(previous: absent, current: accepted, types: types).isEmpty)

        // A first-ever 404 has no profiles, so nothing is reported either.
        let firstAbsent = try #require(HouseholdRules.record(after: .status(404), accountID: main, previous: nil))
        #expect(HouseholdLockRules.removedWayOuts(previous: firstAbsent, current: pinRemoved, types: types).isEmpty)
    }

    @Test
    func `Homestead missing or a refused sign-in doesn't count as removing a PIN`() throws {
        let previous = try household()

        var absent = previous
        absent.homestead = .absent
        #expect(HouseholdLockRules.removedWayOuts(previous: previous, current: absent, types: types).isEmpty)

        var refused = previous
        refused.mainSignInRefused = true
        #expect(HouseholdLockRules.removedWayOuts(previous: previous, current: refused, types: types).isEmpty)
        #expect(HouseholdLockRules.removedWayOuts(previous: nil, current: previous, types: types).isEmpty)
    }

    @Test
    func `removing the main account takes its Full profiles' way outs with it`() throws {
        #expect(try HouseholdLockRules.wayOutsLeaving(with: household(), types: types)
            == [.profileDeleted(ProfileSummary(id: kids, type: .full, hasPin: true))])
        #expect(HouseholdLockRules.wayOutsLeaving(with: nil, types: types).isEmpty)
    }

    // MARK: - The main account's PIN (spec 5)

    @Test
    func `the main PIN update keeps its name and colour`() throws {
        let mainMember = try #require(household().main)

        #expect(HouseholdPinRules.mainPinUpdate(main: mainMember, newPin: "1357", masterPin: "2468") == HomesteadProfileFields(
            profileId: main,
            profileName: "Family",
            pin: "1357",
            avatarColor: "#1F77B4",
            masterPin: "2468"
        ))
        // Removing it sends an empty PIN, which clears it.
        #expect(HouseholdPinRules.mainPinUpdate(main: mainMember, newPin: nil, masterPin: "2468").pin == "")
    }

    // MARK: - A household profile's own PIN (final review I1)

    @Test
    func `a household profile's own PIN comes from its main account's record`() throws {
        let record = try household()

        #expect(HouseholdLockRules.ownPin(profileID: kids, record: record) == .server(profileID: kids))
        #expect(HouseholdLockRules.ownPin(profileID: teen, record: record) == .noPin)
        // Its id as stored here may be written differently from Homestead's (P20); Homestead's is sent.
        let dashed = "22222222-2222-2222-2222-222222222222"
        #expect(HouseholdLockRules.ownPin(profileID: dashed, record: record) == .server(profileID: kids))
    }

    @Test
    func `an own PIN that can't be checked fails closed`() throws {
        let record = try household()

        // Not listed (deleted elsewhere), no record, no Homestead, a refused sign-in, or no main (an administrator).
        #expect(HouseholdLockRules.ownPin(profileID: "99999999999999999999999999999999", record: record) == .unavailable)
        #expect(HouseholdLockRules.ownPin(profileID: kids, record: nil) == .unavailable)

        var absent = record
        absent.homestead = .absent
        #expect(HouseholdLockRules.ownPin(profileID: kids, record: absent) == .unavailable)

        var refused = record
        refused.mainSignInRefused = true
        #expect(HouseholdLockRules.ownPin(profileID: teen, record: refused) == .unavailable)

        var noMain = record
        noMain.main = nil
        #expect(HouseholdLockRules.ownPin(profileID: kids, record: noMain) == .unavailable)

        // Turning a lock on asks for it unless there's no PIN at all.
        #expect(HouseholdLockRules.ownPinIsAsked(.server(profileID: kids)))
        #expect(HouseholdLockRules.ownPinIsAsked(.unavailable))
        #expect(!HouseholdLockRules.ownPinIsAsked(.noPin))
    }

    @Test
    func `only a 2xx from verify-pin confirms an own PIN`() {
        #expect(HouseholdLockRules.ownPinCheck(status: 200) == .match)
        #expect(HouseholdLockRules.ownPinCheck(status: 204) == .match)
        #expect(HouseholdLockRules.ownPinCheck(status: 400) == .wrong)
        #expect(HouseholdLockRules.ownPinCheck(status: 429) == .tooMany)
        #expect(HouseholdLockRules.ownPinCheck(status: 401) == .refused)
        #expect(HouseholdLockRules.ownPinCheck(status: 403) == .refused)
        #expect(HouseholdLockRules.ownPinCheck(status: 404) == .refused)
        #expect(HouseholdLockRules.ownPinCheck(status: 500) == .unreachable)
        #expect(HouseholdLockRules.ownPinCheck(status: nil) == .unreachable)
    }

    @Test
    func `a household profile's PIN row points to its main account`() {
        #expect(HouseholdCopy.ownPinSetByMain(main: "Family") == "Your PIN is set from Family's Settings.")
    }

    // MARK: - A server check that couldn't be made (owner, 15 Nov)

    @Test
    func `an unchecked unlock entry is taken back only when no PIN on this TV has its length`() {
        let silent: [HouseholdOwnPinCheck] = [.unreachable]

        #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: silent))
        #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: ["654321"], answers: silent))
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: ["1234"], answers: silent))
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: ["654321", "9876"], answers: silent))
    }

    @Test
    func `an unlock entry is taken back only when no server called it wrong or refused it`() {
        // Every server silent (5xx counts as no answer too): taken back.
        #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.unreachable, .unreachable]))

        // Mixed answers (fix round 1, I1): one server checked it, so it stays counted.
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.unreachable, .wrong]))
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.wrong, .unreachable]))

        // Homestead's limit (NER-977) said nothing about the PIN, so it's taken back like no answer, unless
        // another server called it wrong or refused it.
        #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.tooMany]))
        #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.unreachable, .tooMany]))
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.tooMany, .wrong]))
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.tooMany, .refused]))
        // A PIN on this TV with its length was guessed at too, so it stays counted.
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: ["1234"], answers: [.tooMany]))

        // A refusal, or a sign-in that isn't on this TV, stays counted, as for the own-PIN check.
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.unreachable, .refused]))
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [.refused]))

        // Nothing was asked: nothing to take back.
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: []))
    }

    // MARK: - Which mains' PINs on this TV were tried (NER-977)

    @Test
    func `a main's PIN on this TV is tried only when its server couldn't check the entry`() {
        let pins = ["main-a": "1234", "main-b": "5678"]

        // No answer or a refusal: this TV's copy stood in, so it was guessed at.
        #expect(HouseholdLockRules.triedFallbackPins(pins, answers: ["main-a": .unreachable]) == ["1234"])
        #expect(HouseholdLockRules.triedFallbackPins(pins, answers: ["main-a": .refused]) == ["1234"])

        // Homestead's limit (429) or a wrong PIN: the server answered, so this TV's copy wasn't tried.
        #expect(HouseholdLockRules.triedFallbackPins(pins, answers: ["main-a": .tooMany]).isEmpty)
        #expect(HouseholdLockRules.triedFallbackPins(pins, answers: ["main-a": .wrong]).isEmpty)
        #expect(HouseholdLockRules.triedFallbackPins(pins, answers: ["main-a": .match]).isEmpty)
    }

    @Test
    func `with mixed answers, only the mains without an answer count`() {
        let pins = ["main-a": "1234", "main-b": "5678", "main-c": "2468"]
        let answers: [String: HouseholdOwnPinCheck] = ["main-a": .tooMany, "main-b": .unreachable, "main-c": .wrong]

        #expect(HouseholdLockRules.triedFallbackPins(pins, answers: answers) == ["5678"])
    }

    @Test
    func `a main with no PIN on this TV, or that wasn't asked, adds nothing`() {
        #expect(HouseholdLockRules.triedFallbackPins(["main-a": "1234"], answers: ["main-b": .unreachable]).isEmpty)
        #expect(HouseholdLockRules.triedFallbackPins(["main-a": "1234"], answers: [:]).isEmpty)
    }

    @Test
    func `a main's 429 doesn't keep the miss through its PIN on this TV`() {
        // The main's 4-digit copy here wasn't tried, so with no other PIN of that length the 429 is taken back.
        let tried = HouseholdLockRules.triedFallbackPins(["main-a": "1234"], answers: ["main-a": .tooMany])
        #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: tried, answers: [.tooMany]))

        // No answer: its copy stood in, so it was guessed at and the miss stays.
        let silent = HouseholdLockRules.triedFallbackPins(["main-a": "1234"], answers: ["main-a": .unreachable])
        #expect(!HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: silent, answers: [.unreachable]))
    }

    @Test
    func `the unlock prompt and the own-PIN check agree on each answer`() {
        for check in [HouseholdOwnPinCheck.match, .wrong, .tooMany, .refused, .unreachable] {
            #expect(HouseholdLockRules.takesBackUncheckedMiss("4321", localCandidates: [], answers: [check])
                == HouseholdLockRules.takesBackOwnPinMiss(check))
        }
    }

    @Test
    func `only an unreachable own-PIN check or Homestead's limit is taken back`() {
        #expect(HouseholdLockRules.takesBackOwnPinMiss(.unreachable))
        // NER-977: Homestead's 429 says nothing about the PIN, and its limit stops guessing while it's on.
        #expect(HouseholdLockRules.takesBackOwnPinMiss(.tooMany))
        #expect(!HouseholdLockRules.takesBackOwnPinMiss(.wrong))
        #expect(!HouseholdLockRules.takesBackOwnPinMiss(.refused))
        #expect(!HouseholdLockRules.takesBackOwnPinMiss(.match))
    }
}
