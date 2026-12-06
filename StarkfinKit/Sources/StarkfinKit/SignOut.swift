//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// One profile on this TV, for the sign-out rules. Household profiles don't count towards the last Full profile
/// (household ruling P6) and leave with their main account (S11), which names them.
public struct SignOutAccount: Equatable, Sendable {

    public let summary: ProfileSummary
    /// The name its tile shows in Who's Watching.
    public let name: String
    /// Its household profiles, shown after it in Who's Watching. Empty for every other account, and without
    /// Homestead.
    public let householdProfileNames: [String]
    /// A household profile stored on this TV (opened here before).
    public let isHouseholdProfile: Bool

    public init(summary: ProfileSummary, name: String, householdProfileNames: [String] = [], isHouseholdProfile: Bool = false) {
        self.summary = summary
        self.name = name
        self.householdProfileNames = householdProfileNames
        self.isHouseholdProfile = isHouseholdProfile
    }
}

/// Sign out (owner TV test 16 Nov): removes the signed-in profile's sign-in from this TV, exactly as deleting
/// it from Who's Watching does. Without it, the only profile on a TV, or the last Full profile, could never
/// leave, and a TV with no Full profile left its Restricted profiles stranded.
public enum SignOutRules {

    public static let title = "Sign out"
    public static let signOutButton = "Sign out"
    public static let cancelButton = "Cancel"
    /// A removal failed partway: the session stays, so they can try again (fix round 1, M1).
    public static let partialFailureMessage = "Couldn't sign out everyone. Try again."

    /// Whether the signed-in profile `id` sees Sign out. A Full profile always does, the last one included. While
    /// no profile on this TV is Full, every profile does: there's no Full profile whose control it would bypass.
    /// A household profile never does: it's managed from its main account. `profiles` are this TV's accounts,
    /// without household profiles (`StarkfinProfileStore.typeRuleSummaries`).
    public static func canSignOut(_ id: String, isHouseholdProfile: Bool, in profiles: [ProfileSummary]) -> Bool {
        guard !isHouseholdProfile, let profile = profiles.first(where: { $0.id == id }) else { return false }

        return profile.type == .full || !profiles.contains { $0.type == .full }
    }

    /// Who leaves with `id`. The last Full profile takes every other account with it, so nobody is left
    /// without a Full profile to manage them; anyone else leaves alone. Household profiles are never listed:
    /// they go with their main, which names them.
    public static func alsoSigningOut(_ id: String, in profiles: [SignOutAccount]) -> [SignOutAccount] {
        let accounts = profiles.filter { !$0.isHouseholdProfile }
        guard ProfileTypeRules.isLastFullProfile(id, in: accounts.map(\.summary)) else { return [] }

        return accounts.filter { $0.summary.id != id }
    }

    /// The gate before signing out. Alone: `.signOut`, which only asks a household main for its household PIN.
    /// Taking other profiles along asks the PIN deleting them would (fix round 1, I1), without ever making a
    /// household main set one first (fix round 2, R1).
    public static func gate(alsoSigningOut: [SignOutAccount]) -> ProfileChange {
        alsoSigningOut.isEmpty ? .signOut : .signOutTakingOthers
    }

    /// The others first and the signing-out profile last (fix round 1, M1, M2): a failure stops with the session
    /// still open, and a PIN to leave notice never names a profile that's about to go.
    public static func removalOrder(_ id: String, alsoSigningOut: [SignOutAccount]) -> [String] {
        alsoSigningOut.map(\.summary.id) + [id]
    }

    /// The names the confirmation lists: each account, then its household profiles, as Who's Watching shows them.
    public static func listedNames(_ accounts: [SignOutAccount]) -> [String] {
        accounts.flatMap { [$0.name] + $0.householdProfileNames }
    }

    /// The confirmation. A household main keeps its removal wording, which names its own household profiles; the
    /// last Full profile adds who else leaves.
    public static func message(name: String, householdProfileNames: [String], alsoSigningOut: [SignOutAccount]) -> String {
        let lastFull = alsoSigningOut.isEmpty
            ? nil
            : "\(name) is the last Full profile on this Apple TV. Signing out also signs out \(HouseholdCopy.list(listedNames(alsoSigningOut)))."

        if let removal = HouseholdCopy.removeMainMessage(main: name, profileNames: householdProfileNames) {
            return [removal, lastFull].compactMap(\.self).joined(separator: " ")
        }

        return lastFull ?? "Sign out of \(name) on this Apple TV?"
    }

    /// A locked profile (PIN to leave) gives the unlock PIN before signing out, as it would before leaving:
    /// signing out ends the lock with it (`ProfileLockRules.activeLock`).
    public static func asksUnlockFirst(_ id: String, lockedProfileID: String?) -> Bool {
        lockedProfileID.map { HouseholdRules.sameID($0, id) } ?? false
    }
}
