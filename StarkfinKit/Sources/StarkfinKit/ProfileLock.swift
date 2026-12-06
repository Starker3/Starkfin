//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The Apple TV's profile lock (NER-935). While it's set, every way out of `profileID` needs a parent's PIN
/// or the Lock PIN. Stored on the TV (`Defaults`, `.appSuite`, `starkfinProfileLock`), not with a profile.
public struct ProfileLock: Codable, Equatable, Sendable {

    /// Raw values are stored, so don't rename them.
    public enum Kind: String, Codable, Sendable {
        /// Picking a Restricted profile with PIN to leave on started it. It starts again at the next pick.
        case perProfile
        /// Settings > Profiles > Lock this TV to…. Once unlocked, it stays unlocked.
        case oneOff
    }

    public let profileID: String
    public let kind: Kind

    public init(profileID: String, kind: Kind) {
        self.profileID = profileID
        self.kind = kind
    }
}

/// Where a cold launch lands.
public enum ProfileLockLaunch: Equatable, Sendable {

    /// Straight into the locked profile, without its own PIN.
    case lockedProfile(id: String)
    /// Who's Watching, as on every launch without a lock.
    case whosWatching
}

/// What the unlock prompt does with the digits typed so far. Nothing is matched while typing (Part 2 review
/// C1): if a shorter PIN unlocked on its last digit, deleting that digit or pressing Menu would try PINs
/// without counting a wrong one.
public enum UnlockEntryStep: Equatable, Sendable {

    /// Keep typing. A PIN shorter than the longest one is submitted with Done.
    case keepTyping
    /// The longest PIN's length: the entry is submitted (`ProfileLockRules.unlockSubmission`).
    case submit
}

/// A submitted unlock entry: the last digit at the longest PIN's length, or Done.
public enum UnlockSubmission: Equatable, Sendable {

    /// Fewer than 4 digits: nothing is checked or counted, and the prompt asks again (P1).
    case tooShort
    /// The Lock PIN or a Full profile's PIN.
    case unlocked
    /// One wrong PIN.
    case wrong
}

/// The check before a lock is turned on (owner, 13 Nov evening): PIN to leave, or Lock this TV to….
public enum LockTurnOnCheck: Equatable, Sendable {

    /// No Lock PIN, and your profile has no PIN: set a Lock PIN now (4 digits, entered twice).
    case setLockPin
    /// There's a Lock PIN: enter it. Only the Lock PIN is taken.
    case enterLockPin
    /// No Lock PIN, but your profile has a PIN: enter your own PIN.
    case enterOwnPin
}

/// What's being turned on, for the check's prompt.
public enum LockTurnOnTarget: Equatable, Sendable {

    /// PIN to leave, on this Restricted profile's page.
    case pinToLeave(username: String)
    /// Lock this TV to… this Restricted profile.
    case lockThisTV(username: String)
}

/// A way out of a lock that's being removed (rule 3, owner, 13 Nov evening; deleting and making Restricted
/// added by the controller). Each profile is as it was before the change.
public enum PinRemoval: Equatable, Sendable {

    case lockPin
    /// A profile's own PIN: turned off by itself, or Reset PIN on its page.
    case profilePin(ProfileSummary)
    /// A profile deleted from Settings > Profiles.
    case profileDeleted(ProfileSummary)
    /// A profile made Restricted on its page in Settings > Profiles.
    case madeRestricted(ProfileSummary)
}

/// Profile lock rules (NER-935): which profiles can be locked, when a lock starts, what it blocks, and how
/// the unlock prompt checks a PIN. A profile's PIN to leave flag is a set of profile ids, stored on the TV.
public enum ProfileLockRules {

    // MARK: - Text

    public static let unlockPromptTitle = "Enter a parent's PIN or the Lock PIN"

    /// A wrong PIN in the unlock prompt (NER-948). It takes several PINs, so it names no profile.
    public static let wrongUnlockPinMessage = "That PIN isn't right."

    /// The Lock PIN's Keychain key, next to the profile PINs (`<userId>-pin`).
    public static let lockPinKeychainKey = "starkfin-lock-pin"

    /// The notice when a play link for another profile is refused.
    public static func refusedLinkNotice(lockedUsername: String) -> String {
        "Starkfin is locked to \(lockedUsername)'s profile. Unlock it from the profile button to switch."
    }

    /// The unlock prompt's wait: `PinLockout`'s waits, without a profile's name.
    public static func lockedOutMessage(remaining: TimeInterval) -> String {
        "Too many wrong PINs. Try again in \(PinLockout.waitText(remaining))."
    }

    /// Who's Watching after an HTTP 401. While locked there's no Add profile to point to.
    public static func expiredSignInMessage(username: String, isLocked: Bool) -> String {
        isLocked
            ? "\(username)'s sign-in expired."
            : "\(username)'s sign-in expired. Choose Add profile to sign in again."
    }

    // MARK: - Turning a lock on (owner, 13 Nov evening)

    /// Turning on PIN to leave, or choosing a profile in Lock this TV to…, first asks for the Lock PIN when
    /// there is one, else your own PIN when you have one, else for a new Lock PIN. So a lock is only turned
    /// on with a way out, and only by someone who knows it. Turning PIN to leave off never asks.
    public static func turnOnCheck(hasLockPin: Bool, ownProfileHasPin: Bool) -> LockTurnOnCheck {
        if hasLockPin {
            return .enterLockPin
        }

        return ownProfileHasPin ? .enterOwnPin : .setLockPin
    }

    /// The PIN prompt's title for a check. `nil` for `.setLockPin`, whose new-PIN prompt names its own steps.
    public static func turnOnPrompt(_ check: LockTurnOnCheck, for target: LockTurnOnTarget) -> String? {
        let whose: String
        switch check {
        case .setLockPin: return nil
        case .enterLockPin: whose = "the Lock PIN"
        case .enterOwnPin: whose = "your PIN"
        }

        switch target {
        case let .pinToLeave(username): return "Enter \(whose) to turn on PIN to leave for \(username)"
        case let .lockThisTV(username): return "Enter \(whose) to lock this TV to \(username)"
        }
    }

    /// The new Lock PIN's first prompt; the second is `PinRules.confirmPrompt`.
    public static let newLockPinPrompt = "Enter a \(PinLength.default.rawValue)-digit Lock PIN"

    /// Before a lock is turned on, when a Lock PIN must be set first. The button opens the new-PIN prompt.
    public static let setLockPinFirstTitle = "Set a Lock PIN"
    public static let setLockPinFirstMessage = "A Lock PIN unlocks a locked profile."
    public static let setLockPinFirstButton = "Set Lock PIN"

    /// A wrong PIN in the Lock PIN check. Changing the Lock PIN asks only for your own PIN, so a forgotten
    /// one can be reset.
    public static let wrongLockPinMessage =
        "That isn't the Lock PIN. If you've forgotten it, reset the Lock PIN first, then turn this on again."

    /// The Lock PIN check takes only the Lock PIN. A missing or empty PIN never matches.
    public static func isLockPin(_ entry: String?, lockPin: String?) -> Bool {
        guard let entry, let lockPin, !lockPin.isEmpty else { return false }

        return entry == lockPin
    }

    // MARK: - The Lock PIN

    /// Changing or removing the Lock PIN asks for your own PIN only (nothing without one), never the Lock
    /// PIN: that's how a forgotten Lock PIN is reset.
    public static let changeLockPinPrompt = "Enter your PIN to change the Lock PIN"
    public static let removeLockPinPrompt = "Enter your PIN to remove the Lock PIN"

    // MARK: - Removing a PIN

    /// Removing the Lock PIN or a Full profile's PIN turns PIN to leave off for every profile, and so does
    /// deleting a Full profile with a PIN or making it Restricted: each removes a way out. A Restricted (or
    /// not yet Full) profile's PIN changes nothing. Changing a PIN to a new one changes nothing either.
    public static func turnsOffPinToLeave(_ removal: PinRemoval) -> Bool {
        switch removal {
        case .lockPin: true
        case let .profilePin(profile): profile.type == .full
        case let .profileDeleted(profile), let .madeRestricted(profile): profile.type == .full && profile.hasPin
        }
    }

    /// The stored profiles that had PIN to leave on and lose it, in profile order, for the notice. Empty
    /// when `removal` doesn't turn it off.
    public static func pinToLeaveTurnedOff(by removal: PinRemoval, pinToLeave: Set<String>, profileIDs: [String]) -> [String] {
        pinToLeaveTurnedOff(by: [removal], pinToLeave: pinToLeave, profileIDs: profileIDs)
    }

    /// The same for several removals at once, such as a server's profiles being deleted: any one that
    /// removes a way out turns PIN to leave off.
    public static func pinToLeaveTurnedOff(by removals: [PinRemoval], pinToLeave: Set<String>, profileIDs: [String]) -> [String] {
        guard removals.contains(where: turnsOffPinToLeave) else { return [] }

        return profileIDs.filter { pinToLeave.contains($0) }
    }

    /// The PIN to leave flags after `removals`. Off everywhere clears every flag, including any left by a
    /// profile that isn't stored any more. Otherwise only a deleted profile's own flag goes: its id is
    /// stable, so adding it back must not bring the flag back.
    public static func pinToLeave(after removals: [PinRemoval], current: Set<String>) -> Set<String> {
        guard !removals.contains(where: turnsOffPinToLeave) else { return [] }

        var remaining = current
        for case let .profileDeleted(profile) in removals {
            remaining.remove(profile.id)
        }
        return remaining
    }

    /// "PIN to leave is now off for Mia and Leo." `nil` when nobody had it on.
    public static func pinToLeaveOffNotice(usernames: [String]) -> String? {
        guard let last = usernames.last else { return nil }

        let names = usernames.count == 1 ? last : "\(usernames.dropLast().joined(separator: ", ")) and \(last)"
        return "PIN to leave is now off for \(names)."
    }

    // MARK: - Starting a lock

    /// Only a Restricted profile can be locked: a Full profile can change Settings, so a lock wouldn't hold.
    /// A profile that hasn't chosen its type yet isn't Restricted.
    public static func canBeLocked(_ profile: ProfileSummary) -> Bool {
        profile.type == .restricted && !profile.isNew
    }

    /// Lock this TV to…'s choices, in profile order.
    public static func lockableProfileIDs(_ profiles: [ProfileSummary]) -> [String] {
        profiles.filter { canBeLocked($0) }.map(\.id)
    }

    /// A lock starts only when it can be undone: a Lock PIN, or a Full profile with a PIN.
    public static func canLock(hasLockPin: Bool, profiles: [ProfileSummary]) -> Bool {
        hasLockPin || profiles.contains { $0.type == .full && $0.hasPin }
    }

    /// The lock after `profile` signs in. A lock in force is kept as it is; otherwise a Restricted profile
    /// with PIN to leave on is locked, when a way out exists.
    public static func lockAfterSignIn(
        of profile: ProfileSummary,
        current: ProfileLock?,
        pinToLeave: Set<String>,
        hasLockPin: Bool,
        profiles: [ProfileSummary]
    ) -> ProfileLock? {
        if let current {
            return current
        }

        guard canBeLocked(profile), pinToLeave.contains(profile.id), canLock(hasLockPin: hasLockPin, profiles: profiles) else {
            return nil
        }

        return ProfileLock(profileID: profile.id, kind: .perProfile)
    }

    /// Lock this TV to… `profile`. `nil` when it can't be locked or nothing could undo it.
    public static func oneOffLock(to profile: ProfileSummary, hasLockPin: Bool, profiles: [ProfileSummary]) -> ProfileLock? {
        guard canBeLocked(profile), canLock(hasLockPin: hasLockPin, profiles: profiles) else { return nil }

        return ProfileLock(profileID: profile.id, kind: .oneOff)
    }

    // MARK: - While locked

    /// The lock in force. It ends when its profile isn't stored on this TV any more, or when no way out is
    /// left (ruling R3), so the TV can never be stuck in a profile.
    public static func activeLock(_ lock: ProfileLock?, storedProfileIDs: [String], hasWayOut: Bool) -> ProfileLock? {
        guard let lock, storedProfileIDs.contains(lock.profileID), hasWayOut else { return nil }

        return lock
    }

    /// Where a cold launch lands.
    public static func launch(lock: ProfileLock?, storedProfileIDs: [String], hasWayOut: Bool) -> ProfileLockLaunch {
        guard let active = activeLock(lock, storedProfileIDs: storedProfileIDs, hasWayOut: hasWayOut) else {
            return .whosWatching
        }

        return .lockedProfile(id: active.profileID)
    }

    /// The "Show Who's Watching after" re-ask never runs while locked.
    public static func runsReAsk(lock: ProfileLock?) -> Bool {
        lock == nil
    }

    /// While locked, only the locked profile's play links are followed. IDs compare as `HouseholdRules.sameID`
    /// does, since a household profile's id from Homestead may be written differently (household ruling P20).
    public static func allowsPlayLink(forProfileID profileID: String, lock: ProfileLock?) -> Bool {
        guard let lock else { return true }

        return HouseholdRules.sameID(lock.profileID, profileID)
    }

    // MARK: - Unlocking

    /// The PINs the unlock prompt takes: the Lock PIN and every Full profile's PIN, without blanks or repeats.
    public static func unlockCandidates(lockPin: String?, fullProfilePins: [String?]) -> [String] {
        var candidates: [String] = []
        for pin in [lockPin] + fullProfilePins {
            guard let pin, !pin.isEmpty, !candidates.contains(pin) else { continue }

            candidates.append(pin)
        }
        return candidates
    }

    /// The prompt takes no more digits than this. `nil` with no candidates.
    public static func longestCandidateLength(_ candidates: [String]) -> Int? {
        candidates.map(\.count).max()
    }

    public static func unlockMatches(_ entry: String, candidates: [String]) -> Bool {
        !entry.isEmpty && candidates.contains(entry)
    }

    /// The fewest digits a submitted unlock entry is checked with (P1).
    public static let unlockMinimumLength = 4

    /// Checked after each digit. It never matches: the entry submits at the longest candidate's length, and
    /// a shorter PIN needs Done (Part 2 review C1). With no candidates it never submits.
    public static func unlockEntryStep(_ entry: String, candidates: [String]) -> UnlockEntryStep {
        guard let longest = longestCandidateLength(candidates) else { return .keepTyping }

        return entry.count >= longest ? .submit : .keepTyping
    }

    /// A submitted entry. Every submitted miss is one wrong PIN; fewer than 4 digits is neither checked nor
    /// counted.
    public static func unlockSubmission(_ pin: String, candidates: [String]) -> UnlockSubmission {
        guard pin.count >= unlockMinimumLength else { return .tooShort }

        return unlockMatches(pin, candidates: candidates) ? .unlocked : .wrong
    }
}
