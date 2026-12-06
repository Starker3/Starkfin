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

struct ProfileLockRulesTests {

    private typealias R = ProfileLockRules

    private let dad = ProfileSummary(id: "dad", type: .full, hasPin: true)
    private let mum = ProfileSummary(id: "mum", type: .full, hasPin: false)
    private let mia = ProfileSummary(id: "mia", type: .restricted)
    private let leo = ProfileSummary(id: "leo", type: .restricted, hasPin: true)
    private let newKid = ProfileSummary(id: "new", type: nil, isNew: true)
    private let unmigrated = ProfileSummary(id: "old", type: nil)

    // MARK: - Text

    @Test
    func `copy from the spec`() {
        #expect(R.unlockPromptTitle == "Enter a parent's PIN or the Lock PIN")
        #expect(
            R.refusedLinkNotice(lockedUsername: "Mia")
                == "Starkfin is locked to Mia's profile. Unlock it from the profile button to switch."
        )
        #expect(R.lockPinKeychainKey == "starkfin-lock-pin")
    }

    @Test
    func `a wrong unlock PIN says so, naming no profile`() {
        #expect(R.wrongUnlockPinMessage == "That PIN isn't right.")
    }

    @Test
    func `the unlock prompt's wait has no profile name`() {
        #expect(R.lockedOutMessage(remaining: 30) == "Too many wrong PINs. Try again in 30 seconds.")
        #expect(R.lockedOutMessage(remaining: 120) == "Too many wrong PINs. Try again in 2 minutes.")
    }

    @Test
    func `an expired sign-in while locked doesn't point to Add profile`() {
        #expect(R.expiredSignInMessage(username: "Mia", isLocked: false) == "Mia's sign-in expired. Choose Add profile to sign in again.")
        #expect(R.expiredSignInMessage(username: "Mia", isLocked: true) == "Mia's sign-in expired.")
    }

    // MARK: - Stored state

    @Test
    func `a lock survives being stored`() throws {
        for lock in [ProfileLock(profileID: "mia", kind: .perProfile), ProfileLock(profileID: "leo", kind: .oneOff)] {
            let data = try JSONEncoder().encode(lock)
            #expect(try JSONDecoder().decode(ProfileLock.self, from: data) == lock)
        }
        #expect(ProfileLock.Kind.perProfile.rawValue == "perProfile")
        #expect(ProfileLock.Kind.oneOff.rawValue == "oneOff")
    }

    // MARK: - Which profiles can be locked

    @Test
    func `only a Restricted profile that has chosen its type can be locked`() {
        #expect(R.canBeLocked(mia))
        #expect(R.canBeLocked(leo))
        #expect(!R.canBeLocked(dad))
        #expect(!R.canBeLocked(newKid))
        #expect(!R.canBeLocked(unmigrated))
        #expect(R.lockableProfileIDs([dad, mia, mum, newKid, leo]) == ["mia", "leo"])
    }

    @Test
    func `a lock needs a way out`() {
        #expect(R.canLock(hasLockPin: true, profiles: []))
        #expect(R.canLock(hasLockPin: false, profiles: [dad, mia]))
        #expect(!R.canLock(hasLockPin: false, profiles: [mum, mia]))
        // A Restricted profile's PIN isn't a way out.
        #expect(!R.canLock(hasLockPin: false, profiles: [mum, leo]))
        #expect(!R.canLock(hasLockPin: false, profiles: []))
    }

    // MARK: - Starting a lock

    @Test
    func `signing in to a Restricted profile with PIN to leave locks it`() {
        let lock = R.lockAfterSignIn(of: mia, current: nil, pinToLeave: ["mia"], hasLockPin: false, profiles: [dad, mia])
        #expect(lock == ProfileLock(profileID: "mia", kind: .perProfile))
    }

    @Test
    func `no lock without PIN to leave`() {
        #expect(R.lockAfterSignIn(of: mia, current: nil, pinToLeave: ["leo"], hasLockPin: true, profiles: [dad, mia, leo]) == nil)
        #expect(R.lockAfterSignIn(of: mia, current: nil, pinToLeave: [], hasLockPin: true, profiles: [dad, mia]) == nil)
    }

    @Test
    func `a Full or new profile is never locked, even with the flag`() {
        #expect(R.lockAfterSignIn(of: dad, current: nil, pinToLeave: ["dad"], hasLockPin: true, profiles: [dad]) == nil)
        #expect(R.lockAfterSignIn(of: newKid, current: nil, pinToLeave: ["new"], hasLockPin: true, profiles: [dad, newKid]) == nil)
    }

    @Test
    func `a per-profile lock whose ways out were removed doesn't start`() {
        #expect(R.lockAfterSignIn(of: mia, current: nil, pinToLeave: ["mia"], hasLockPin: false, profiles: [mum, mia]) == nil)
    }

    @Test
    func `a lock in force is kept as it is`() {
        let oneOff = ProfileLock(profileID: "mia", kind: .oneOff)
        #expect(R.lockAfterSignIn(of: mia, current: oneOff, pinToLeave: ["mia"], hasLockPin: true, profiles: [dad, mia]) == oneOff)
        #expect(R.lockAfterSignIn(of: leo, current: oneOff, pinToLeave: ["leo"], hasLockPin: true, profiles: [dad, mia, leo]) == oneOff)
    }

    @Test
    func `Lock this TV to locks a Restricted profile once`() {
        #expect(R.oneOffLock(to: mia, hasLockPin: true, profiles: [mum, mia]) == ProfileLock(profileID: "mia", kind: .oneOff))
        #expect(R.oneOffLock(to: mia, hasLockPin: false, profiles: [dad, mia]) == ProfileLock(profileID: "mia", kind: .oneOff))
        #expect(R.oneOffLock(to: mia, hasLockPin: false, profiles: [mum, mia]) == nil)
        #expect(R.oneOffLock(to: dad, hasLockPin: true, profiles: [dad]) == nil)
    }

    // MARK: - While locked

    @Test
    func `a lock holds while its profile is stored and a way out exists`() {
        let lock = ProfileLock(profileID: "mia", kind: .perProfile)
        #expect(R.activeLock(nil, storedProfileIDs: ["mia"], hasWayOut: true) == nil)
        #expect(R.activeLock(lock, storedProfileIDs: ["dad", "mia"], hasWayOut: true) == lock)
        #expect(R.activeLock(lock, storedProfileIDs: ["dad"], hasWayOut: true) == nil)
        #expect(R.activeLock(lock, storedProfileIDs: ["dad", "mia"], hasWayOut: false) == nil)
    }

    @Test
    func `launch lands in the locked profile, or Who's Watching`() {
        let lock = ProfileLock(profileID: "mia", kind: .oneOff)
        #expect(R.launch(lock: nil, storedProfileIDs: ["mia"], hasWayOut: true) == .whosWatching)
        #expect(R.launch(lock: lock, storedProfileIDs: ["dad", "mia"], hasWayOut: true) == .lockedProfile(id: "mia"))
        #expect(R.launch(lock: lock, storedProfileIDs: ["dad"], hasWayOut: true) == .whosWatching)
        #expect(R.launch(lock: lock, storedProfileIDs: ["mia"], hasWayOut: false) == .whosWatching)
    }

    @Test
    func `the re-ask never runs while locked`() {
        #expect(R.runsReAsk(lock: nil))
        #expect(!R.runsReAsk(lock: ProfileLock(profileID: "mia", kind: .perProfile)))
    }

    @Test
    func `while locked only the locked profile's links play`() {
        let lock = ProfileLock(profileID: "mia", kind: .perProfile)
        #expect(R.allowsPlayLink(forProfileID: "dad", lock: nil))
        #expect(R.allowsPlayLink(forProfileID: "mia", lock: lock))
        #expect(!R.allowsPlayLink(forProfileID: "dad", lock: lock))
        #expect(!R.allowsPlayLink(forProfileID: "leo", lock: lock))
    }

    @Test
    func `a locked profile's link matches its id however it's written`() {
        let lock = ProfileLock(profileID: "0a1b2c3d4e5f60718293a4b5c6d7e8f9", kind: .oneOff)
        #expect(R.allowsPlayLink(forProfileID: "0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9", lock: lock))
        #expect(!R.allowsPlayLink(forProfileID: "1a1b2c3d-4e5f-6071-8293-a4b5c6d7e8f9", lock: lock))
    }

    // MARK: - Unlocking

    @Test
    func `the Lock PIN and every Full profile's PIN unlock`() {
        #expect(R.unlockCandidates(lockPin: "1234", fullProfilePins: ["555555", nil, "", "1234"]) == ["1234", "555555"])
        #expect(R.unlockCandidates(lockPin: nil, fullProfilePins: ["9999"]) == ["9999"])
        #expect(R.unlockCandidates(lockPin: nil, fullProfilePins: []).isEmpty)
        #expect(R.longestCandidateLength(["1234", "555555"]) == 6)
        #expect(R.longestCandidateLength([]) == nil)
    }

    @Test
    func `an entry matches only a whole candidate`() {
        let candidates = ["1234", "555555"]
        #expect(R.unlockMatches("1234", candidates: candidates))
        #expect(R.unlockMatches("555555", candidates: candidates))
        #expect(!R.unlockMatches("5555", candidates: candidates))
        #expect(!R.unlockMatches("", candidates: candidates))
        #expect(!R.unlockMatches("", candidates: [""]))
    }

    @Test
    func `with one length, the entry submits at that length`() {
        let candidates = ["1234", "9876"]
        #expect(R.unlockEntryStep("", candidates: candidates) == .keepTyping)
        #expect(R.unlockEntryStep("123", candidates: candidates) == .keepTyping)
        #expect(R.unlockEntryStep("1234", candidates: candidates) == .submit)
        #expect(R.unlockEntryStep("1111", candidates: candidates) == .submit)

        #expect(R.unlockSubmission("1234", candidates: candidates) == .unlocked)
        #expect(R.unlockSubmission("9876", candidates: candidates) == .unlocked)
        #expect(R.unlockSubmission("1111", candidates: candidates) == .wrong)
    }

    @Test
    func `with 4- and 6-digit PINs, nothing unlocks before submit`() {
        // Part 2 review C1: a 4-digit match mustn't unlock on its 4th digit, or delete and Menu would try
        // 4-digit PINs without a wrong PIN being counted.
        let candidates = ["1234", "555555"]
        for entry in ["1", "12", "123", "1234", "12345", "5555", "55555"] {
            #expect(R.unlockEntryStep(entry, candidates: candidates) == .keepTyping)
        }
        #expect(R.unlockEntryStep("555555", candidates: candidates) == .submit)
        #expect(R.unlockEntryStep("999999", candidates: candidates) == .submit)

        // Done after 4 digits submits them: a match unlocks, a miss is one wrong PIN.
        #expect(R.unlockSubmission("1234", candidates: candidates) == .unlocked)
        #expect(R.unlockSubmission("5555", candidates: candidates) == .wrong)
        #expect(R.unlockSubmission("55555", candidates: candidates) == .wrong)
        #expect(R.unlockSubmission("555555", candidates: candidates) == .unlocked)
        #expect(R.unlockSubmission("999999", candidates: candidates) == .wrong)
    }

    @Test
    func `an older PIN of another length needs Done`() {
        let candidates = ["12345", "999999"]
        #expect(R.unlockEntryStep("12345", candidates: candidates) == .keepTyping)
        #expect(R.unlockEntryStep("111111", candidates: candidates) == .submit)
        #expect(R.unlockSubmission("12345", candidates: candidates) == .unlocked)
        #expect(R.unlockSubmission("11111", candidates: candidates) == .wrong)
    }

    @Test
    func `fewer than 4 digits are neither checked nor counted, and no candidates never unlock`() {
        #expect(R.unlockSubmission("", candidates: ["1234"]) == .tooShort)
        #expect(R.unlockSubmission("123", candidates: ["1234"]) == .tooShort)
        #expect(R.unlockSubmission("123", candidates: ["123"]) == .tooShort)
        #expect(R.unlockSubmission("12345", candidates: ["1234"]) == .wrong)
        #expect(R.unlockEntryStep("1234", candidates: []) == .keepTyping)
        #expect(R.unlockSubmission("1234", candidates: []) == .wrong)
    }

    // MARK: - Turning a lock on (owner, 13 Nov evening)

    @Test
    func `turning a lock on checks the Lock PIN first, else your own PIN, else sets a Lock PIN`() {
        #expect(R.turnOnCheck(hasLockPin: true, ownProfileHasPin: true) == .enterLockPin)
        #expect(R.turnOnCheck(hasLockPin: true, ownProfileHasPin: false) == .enterLockPin)
        #expect(R.turnOnCheck(hasLockPin: false, ownProfileHasPin: true) == .enterOwnPin)
        #expect(R.turnOnCheck(hasLockPin: false, ownProfileHasPin: false) == .setLockPin)
    }

    @Test
    func `the turn-on prompts name what's being turned on`() {
        #expect(
            R.turnOnPrompt(.enterLockPin, for: .pinToLeave(username: "Mia"))
                == "Enter the Lock PIN to turn on PIN to leave for Mia"
        )
        #expect(R.turnOnPrompt(.enterLockPin, for: .lockThisTV(username: "Mia")) == "Enter the Lock PIN to lock this TV to Mia")
        #expect(R.turnOnPrompt(.enterOwnPin, for: .pinToLeave(username: "Leo")) == "Enter your PIN to turn on PIN to leave for Leo")
        #expect(R.turnOnPrompt(.enterOwnPin, for: .lockThisTV(username: "Leo")) == "Enter your PIN to lock this TV to Leo")
        // Setting a Lock PIN uses the new-PIN prompt's own steps.
        #expect(R.turnOnPrompt(.setLockPin, for: .pinToLeave(username: "Mia")) == nil)
    }

    @Test
    func `the set-a-Lock-PIN step and the wrong Lock PIN message`() {
        #expect(R.setLockPinFirstTitle == "Set a Lock PIN")
        #expect(R.setLockPinFirstMessage == "A Lock PIN unlocks a locked profile.")
        #expect(R.setLockPinFirstButton == "Set Lock PIN")
        #expect(
            R.wrongLockPinMessage
                == "That isn't the Lock PIN. If you've forgotten it, reset the Lock PIN first, then turn this on again."
        )
    }

    @Test
    func `the Lock PIN check accepts only the Lock PIN`() {
        #expect(R.isLockPin("1234", lockPin: "1234"))
        #expect(!R.isLockPin("4321", lockPin: "1234"))
        #expect(!R.isLockPin("", lockPin: ""))
        #expect(!R.isLockPin(nil, lockPin: "1234"))
        #expect(!R.isLockPin("1234", lockPin: nil))
    }

    @Test
    func `changing or removing the Lock PIN asks for your own PIN`() {
        #expect(R.changeLockPinPrompt == "Enter your PIN to change the Lock PIN")
        #expect(R.removeLockPinPrompt == "Enter your PIN to remove the Lock PIN")
    }

    // MARK: - Removing a PIN turns PIN to leave off everywhere

    @Test
    func `removing the Lock PIN or a Full profile's PIN turns PIN to leave off`() {
        #expect(R.turnsOffPinToLeave(.lockPin))
        #expect(R.turnsOffPinToLeave(.profilePin(dad)))
        #expect(R.turnsOffPinToLeave(.profilePin(mum)))
        #expect(!R.turnsOffPinToLeave(.profilePin(leo)))
        #expect(!R.turnsOffPinToLeave(.profilePin(newKid)))
        #expect(!R.turnsOffPinToLeave(.profilePin(unmigrated)))
    }

    @Test
    func `deleting a Full profile with a PIN, or making it Restricted, turns PIN to leave off`() {
        #expect(R.turnsOffPinToLeave(.profileDeleted(dad)))
        #expect(R.turnsOffPinToLeave(.madeRestricted(dad)))
        // Without a PIN it was never a way out.
        #expect(!R.turnsOffPinToLeave(.profileDeleted(mum)))
        #expect(!R.turnsOffPinToLeave(.madeRestricted(mum)))
        // A Restricted or new profile's PIN was never a way out either.
        #expect(!R.turnsOffPinToLeave(.profileDeleted(leo)))
        #expect(!R.turnsOffPinToLeave(.madeRestricted(leo)))
        #expect(!R.turnsOffPinToLeave(.profileDeleted(newKid)))
        #expect(R.pinToLeaveTurnedOff(by: .profileDeleted(dad), pinToLeave: ["mia"], profileIDs: ["mia", "leo"]) == ["mia"])
        #expect(R.pinToLeaveTurnedOff(by: .madeRestricted(mum), pinToLeave: ["mia"], profileIDs: ["mia", "leo"]).isEmpty)
    }

    @Test
    func `the profiles that lose PIN to leave, in profile order`() {
        let order = ["dad", "mia", "mum", "leo"]
        #expect(R.pinToLeaveTurnedOff(by: .lockPin, pinToLeave: ["leo", "mia"], profileIDs: order) == ["mia", "leo"])
        #expect(R.pinToLeaveTurnedOff(by: .profilePin(dad), pinToLeave: ["leo"], profileIDs: order) == ["leo"])
        // A flag for a profile that isn't stored any more is cleared, but not named.
        #expect(R.pinToLeaveTurnedOff(by: .lockPin, pinToLeave: ["gone"], profileIDs: order).isEmpty)
        #expect(R.pinToLeaveTurnedOff(by: .lockPin, pinToLeave: [], profileIDs: order).isEmpty)
        // A Restricted profile's PIN changes nothing.
        #expect(R.pinToLeaveTurnedOff(by: .profilePin(leo), pinToLeave: ["mia", "leo"], profileIDs: order).isEmpty)
    }

    @Test
    func `off everywhere clears every flag, including profiles that aren't stored any more`() {
        #expect(R.pinToLeave(after: [.lockPin], current: ["mia", "gone"]).isEmpty)
        #expect(R.pinToLeave(after: [.profileDeleted(leo), .profileDeleted(dad)], current: ["mia", "gone"]).isEmpty)
        // Nothing turned off: only a deleted profile's own flag goes.
        #expect(R.pinToLeave(after: [.profileDeleted(leo)], current: ["mia", "leo"]) == ["mia"])
        #expect(R.pinToLeave(after: [.profilePin(leo)], current: ["mia", "leo"]) == ["mia", "leo"])
        #expect(R.pinToLeave(after: [.profileDeleted(mum)], current: ["mia"]) == ["mia"])
        #expect(R.pinToLeave(after: [], current: ["mia"]) == ["mia"])
    }

    @Test
    func `several profiles deleted at once (a server) turn PIN to leave off when any was a way out`() {
        let order = ["mia", "sam"]
        #expect(R.pinToLeaveTurnedOff(by: [.profileDeleted(leo), .profileDeleted(dad)], pinToLeave: ["sam", "mia"], profileIDs: order) == [
            "mia",
            "sam"
        ])
        #expect(R.pinToLeaveTurnedOff(by: [.profileDeleted(leo), .profileDeleted(mum)], pinToLeave: ["mia"], profileIDs: order).isEmpty)
        #expect(R.pinToLeaveTurnedOff(by: [], pinToLeave: ["mia"], profileIDs: order).isEmpty)
    }

    @Test
    func `a new Lock PIN's prompt says it's the Lock PIN`() {
        #expect(R.newLockPinPrompt == "Enter a 4-digit Lock PIN")
    }

    @Test
    func `the notice names the profiles that lost PIN to leave`() {
        #expect(R.pinToLeaveOffNotice(usernames: []) == nil)
        #expect(R.pinToLeaveOffNotice(usernames: ["Mia"]) == "PIN to leave is now off for Mia.")
        #expect(R.pinToLeaveOffNotice(usernames: ["Mia", "Leo"]) == "PIN to leave is now off for Mia and Leo.")
        #expect(R.pinToLeaveOffNotice(usernames: ["Mia", "Leo", "Sam"]) == "PIN to leave is now off for Mia, Leo and Sam.")
    }
}
