//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A Full household profile whose PIN, checked by Homestead's `/verify-pin` with its main account's sign-in,
/// unlocks the profile lock (household profiles spec 5).
public struct ServerPinWayOut: Equatable, Sendable {

    public let profileID: String
    public let mainID: String

    public init(profileID: String, mainID: String) {
        self.profileID = profileID
        self.mainID = mainID
    }
}

/// A submitted unlock entry when server PINs can unlock too.
public enum HouseholdUnlockSubmission: Equatable, Sendable {

    /// Fewer than 4 digits: nothing is checked or counted, and the prompt asks again (P1).
    case tooShort
    case unlocked
    /// No PIN on this TV matches, and it's not 4 digits or there are no server PINs: one wrong PIN.
    case wrong
    /// 4 digits that no PIN on this TV matches: ask Homestead.
    case checkServer
}

/// The profile lock with household profiles (spec 5). The lock's own rules stay in `ProfileLockRules`; these
/// add a Full household profile's server PIN as a way out, as long as its main account's sign-in is on this
/// TV, Homestead is there and the sign-in isn't refused.
public enum HouseholdLockRules {

    // MARK: - Way outs

    /// `types` is each household profile's type on this TV, keyed by `HouseholdRules.normalizedID`; household
    /// profiles are Restricted unless the parent chose Full. `mainsWithSignIn` are the accounts whose sign-in is
    /// in the Keychain.
    public static func serverPinWayOuts(
        records: [String: HouseholdRecord],
        types: [String: ProfileType],
        mainsWithSignIn: Set<String>
    ) -> [ServerPinWayOut] {
        records.keys.sorted().flatMap { mainID -> [ServerPinWayOut] in
            guard let record = records[mainID],
                  record.homestead == .present,
                  !record.mainSignInRefused,
                  mainsWithSignIn.contains(where: { HouseholdRules.sameID($0, mainID) })
            else { return [] }

            return record.profiles
                .filter { isServerPinWayOut($0, types: types) }
                .map { ServerPinWayOut(profileID: $0.id, mainID: mainID) }
        }
    }

    /// A Full household profile whose PIN Homestead always checks: it has one, and Homestead doesn't skip it on
    /// the local network. With the skip on, `/verify-pin` answers 200 to any digits (Part 2 review I1).
    static func isServerPinWayOut(_ member: HouseholdMember, types: [String: ProfileType]) -> Bool {
        member.hasPin && !member.bypassPinOnLocalNetwork && profileType(of: member, in: types) == .full
    }

    /// A household profile's type in `types`, which is keyed by `HouseholdRules.normalizedID`: Homestead's ids
    /// and the ids stored on this TV may differ in dashes and case (P20).
    static func profileType(of member: HouseholdMember, in types: [String: ProfileType]) -> ProfileType? {
        types[HouseholdRules.normalizedID(member.id)]
    }

    public static func canLock(hasLockPin: Bool, profiles: [ProfileSummary], serverPinWayOuts: [ServerPinWayOut]) -> Bool {
        ProfileLockRules.canLock(hasLockPin: hasLockPin, profiles: profiles) || !serverPinWayOuts.isEmpty
    }

    /// `ProfileLockRules.lockAfterSignIn`, with server way outs counting.
    public static func lockAfterSignIn(
        of profile: ProfileSummary,
        current: ProfileLock?,
        pinToLeave: Set<String>,
        hasLockPin: Bool,
        profiles: [ProfileSummary],
        serverPinWayOuts: [ServerPinWayOut]
    ) -> ProfileLock? {
        // `hasLockPin` is only used for "a way out exists".
        ProfileLockRules.lockAfterSignIn(
            of: profile,
            current: current,
            pinToLeave: pinToLeave,
            hasLockPin: hasLockPin || !serverPinWayOuts.isEmpty,
            profiles: profiles
        )
    }

    /// `ProfileLockRules.oneOffLock`, with server way outs counting.
    public static func oneOffLock(
        to profile: ProfileSummary,
        hasLockPin: Bool,
        profiles: [ProfileSummary],
        serverPinWayOuts: [ServerPinWayOut]
    ) -> ProfileLock? {
        ProfileLockRules.oneOffLock(to: profile, hasLockPin: hasLockPin || !serverPinWayOuts.isEmpty, profiles: profiles)
    }

    // MARK: - The unlock prompt

    /// The prompt takes no more digits than this, and submits at this length: 4 for server PINs, or a
    /// leftover longer PIN's length on this TV.
    public static func maxEntryLength(localCandidates: [String], hasServerCandidates: Bool) -> Int? {
        let local = ProfileLockRules.longestCandidateLength(localCandidates)
        guard hasServerCandidates else { return local }

        return max(local ?? 0, HouseholdPinRules.length)
    }

    /// Checked after each digit. It never matches (Part 2 review C1): the entry submits at
    /// `maxEntryLength`, and a shorter one needs Done. Without server PINs it's
    /// `ProfileLockRules.unlockEntryStep`.
    public static func unlockEntryStep(_ entry: String, localCandidates: [String], hasServerCandidates: Bool) -> UnlockEntryStep {
        guard let longest = maxEntryLength(localCandidates: localCandidates, hasServerCandidates: hasServerCandidates) else {
            return .keepTyping
        }

        return entry.count >= longest ? .submit : .keepTyping
    }

    /// A submitted entry: the PINs on this TV first, then the server for 4 digits.
    public static func unlockSubmission(_ pin: String, localCandidates: [String], hasServerCandidates: Bool) -> HouseholdUnlockSubmission {
        switch ProfileLockRules.unlockSubmission(pin, candidates: localCandidates) {
        case .tooShort:
            .tooShort
        case .unlocked:
            .unlocked
        case .wrong:
            hasServerCandidates && checksServer(pin) ? .checkServer : .wrong
        }
    }

    /// An entry the server could take: 4 digits.
    public static func checksServer(_ entry: String) -> Bool {
        HouseholdPinRules.isValid(entry)
    }

    /// Whether a submitted entry is taken off the wrong-PIN count again (owner, 15 Nov). It was counted before
    /// the server was asked (N1). `answers` is what each server PIN asked for it said, in the own-PIN check's
    /// terms.
    /// - Only when **no** server checked it: every answer is "no answer" or Homestead's own limit
    ///   (`takesBackOwnPinMiss`). A wrong PIN or a refusal from any of them keeps it counted (fix round 1, I1).
    /// - And only when no PIN on this TV has its length, since then this TV couldn't have matched it; otherwise
    ///   unplugging the network would allow unlimited guesses at the PINs on this TV.
    public static func takesBackUncheckedMiss(_ entry: String, localCandidates: [String], answers: [HouseholdOwnPinCheck]) -> Bool {
        !answers.isEmpty
            && answers.allSatisfy(takesBackOwnPinMiss)
            && !localCandidates.contains { $0.count == entry.count }
    }

    /// The household mains' PINs on this TV that an unlock entry was tried against, by main id (`fallbackPins`
    /// and `answers`, each main's own-PIN answer). A main's copy here stands in only when its server couldn't
    /// check the entry: no answer or a refusal. A wrong PIN or Homestead's limit (429, NER-977) is an answer, so
    /// that copy wasn't tried. A match among them unlocks, and they count as guessed at for
    /// `takesBackUncheckedMiss`.
    public static func triedFallbackPins(_ fallbackPins: [String: String], answers: [String: HouseholdOwnPinCheck]) -> [String] {
        answers
            .sorted { $0.key < $1.key }
            .compactMap { id, check in
                check == .unreachable || check == .refused ? fallbackPins[id] : nil
            }
    }

    // MARK: - A way out going

    /// What a fresh list took away: a Full profile's server PIN removed or skipped on the local network, or
    /// the profile deleted, on any device. Homestead missing or a refused sign-in only hides way outs for now,
    /// so a current record like that doesn't count. The previous one may be either (Part 2 review I3): a record
    /// kept on a 404 or 401 still holds the last accepted profiles, which is what to compare with.
    public static func removedWayOuts(previous: HouseholdRecord?, current: HouseholdRecord?, types: [String: ProfileType]) -> [PinRemoval] {
        guard let previous,
              let current, current.homestead == .present, !current.mainSignInRefused
        else { return [] }

        var removals: [PinRemoval] = []
        for member in previous.profiles where isServerPinWayOut(member, types: types) {
            let before = ProfileSummary(id: member.id, type: .full, hasPin: true)

            if let now = current.profiles.first(where: { HouseholdRules.sameID($0.id, member.id) }) {
                // Its PIN removed, or no longer asked for on the local network.
                if !now.hasPin || now.bypassPinOnLocalNetwork {
                    removals.append(.profilePin(before))
                }
            } else {
                removals.append(.profileDeleted(before))
            }
        }
        return removals
    }

    /// Removing a main account from this TV takes its Full profiles' way outs with it (spec 5, 7).
    public static func wayOutsLeaving(with record: HouseholdRecord?, types: [String: ProfileType]) -> [PinRemoval] {
        guard let record, record.homestead == .present, !record.mainSignInRefused else { return [] }

        return record.profiles
            .filter { isServerPinWayOut($0, types: types) }
            .map { .profileDeleted(ProfileSummary(id: $0.id, type: .full, hasPin: true)) }
    }
}

// MARK: - A household profile's own PIN (final review I1)

/// A signed-in household profile's own PIN, asked before a protected change: turning the wrong-PIN limit off,
/// changing or removing the Lock PIN, making another profile Full or deleting one, or turning a lock on. Its
/// PIN is on Homestead, so this TV can't check it itself.
public enum HouseholdOwnPin: Equatable, Sendable {

    /// No PIN on the server: nothing is asked, as for a profile on this TV without one.
    case noPin
    /// Asked on the household PIN keyboard and checked by `/verify-pin` with the main account's sign-in.
    /// `profileID` is Homestead's id for it.
    case server(profileID: String)
    /// It can't be checked now: Homestead isn't there, the main account's sign-in is refused, or the profile
    /// isn't in its list. The change doesn't happen (fails closed).
    case unavailable
}

/// How `/verify-pin` answered an own-PIN check.
public enum HouseholdOwnPinCheck: Equatable, Sendable {

    case match
    case wrong
    case tooMany
    /// The main account's sign-in was refused, or the profile is gone (401, 403, 404).
    case refused
    /// No answer, or one that isn't a check (fails closed).
    case unreachable
}

public extension HouseholdLockRules {

    /// `profileID`'s own PIN, from its main account's record.
    static func ownPin(profileID: String, record: HouseholdRecord?) -> HouseholdOwnPin {
        guard let record,
              record.homestead == .present,
              !record.mainSignInRefused,
              record.main != nil,
              let member = record.profiles.first(where: { HouseholdRules.sameID($0.id, profileID) })
        else {
            return .unavailable
        }

        return member.hasPin ? .server(profileID: member.id) : .noPin
    }

    /// Whether turning a lock on counts the profile as having its own PIN (`ProfileLockRules.turnOnCheck`).
    /// One that can't be checked counts, so the check then fails closed instead of skipping it.
    static func ownPinIsAsked(_ ownPin: HouseholdOwnPin) -> Bool {
        ownPin != .noPin
    }

    /// Whether an own-PIN check's count is taken back (owner, 15 Nov). That PIN is only ever checked on the
    /// server, so a check that couldn't be made doesn't count. Nor does Homestead's own limit (429, NER-977):
    /// it said nothing about the PIN, and it's what stops guessing while it's on, so counting it too would make
    /// this TV's wait grow on the right PIN. A wrong PIN or a refusal stays counted, and so does a force-quit
    /// while waiting, since it was counted before the server was asked.
    static func takesBackOwnPinMiss(_ check: HouseholdOwnPinCheck) -> Bool {
        check == .unreachable || check == .tooMany
    }

    /// `/verify-pin`'s status: a 2xx is a match, `nil` is no answer. Only a match lets the change happen.
    static func ownPinCheck(status: Int?) -> HouseholdOwnPinCheck {
        guard let status else { return .unreachable }

        switch status {
        case 200 ..< 300: return .match
        case 400: return .wrong
        case 429: return .tooMany
        case 401, 403, 404: return .refused
        default: return .unreachable
        }
    }
}

public extension HouseholdPinRules {

    /// The main account's own PIN, sent to Homestead as an update on itself (spec 5). Homestead resets a left-out
    /// colour, so the colour it has is sent back. `nil` removes the PIN (`""`).
    static func mainPinUpdate(main: HouseholdMember, newPin: String?, masterPin: String?) -> HomesteadProfileFields {
        HomesteadProfileFields(
            profileId: main.id,
            profileName: main.name,
            pin: newPin ?? "",
            avatarColor: main.avatarColor,
            masterPin: masterPin
        )
    }
}

public extension HouseholdCopy {

    static let serverPinUnchecked = "Couldn't check that PIN with the server. Try again."

    /// A household profile's own PIN row in its settings is replaced by this (final review I1).
    static func ownPinSetByMain(main: String) -> String {
        "Your PIN is set from \(main)'s Settings."
    }
}
