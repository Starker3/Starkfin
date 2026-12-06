//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileLockStore.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import Foundation

// StarkfinKit owns the type but can't import Defaults, so the app adds the storage conformance.
extension ProfileLock: @retroactive Defaults.Serializable {}

extension Defaults.Keys {

    /// The profile this Apple TV is locked to (NER-935). The lock belongs to the TV, not a profile. Defaults
    /// observes keys by key path, so the name has no dot: a dotted name saves but never updates a page.
    static let starkfinProfileLock = Key<ProfileLock?>("starkfinProfileLock", suite: .appSuite)

    /// Restricted profiles with PIN to leave on, by profile id. Set by a Full profile in Settings > Profiles.
    static let starkfinPinToLeave = Key<Set<String>>("starkfinPinToLeave", default: [], suite: .appSuite)
}

/// The profile lock's state on this Apple TV (NER-935): the lock, the PIN to leave flags and the Lock PIN.
/// The decisions are `ProfileLockRules`. Read when something happens (launch, a sign-in, a link, a prompt),
/// never per frame; views observe `Defaults.Keys.starkfinProfileLock` with `@Default`.
enum StarkfinProfileLockStore {

    // MARK: - Lock PIN

    /// Optional, one per Apple TV, in the Keychain next to the profile PINs. A new one is 4 digits (owner,
    /// 15 Nov); an older 6-digit one keeps working until it's changed.
    static var lockPin: String? {
        Container.shared.keychainService().get(ProfileLockRules.lockPinKeychainKey)
    }

    static var hasLockPin: Bool {
        lockPin != nil
    }

    static func setLockPin(_ pin: String) {
        Container.shared.keychainService().set(pin, forKey: ProfileLockRules.lockPinKeychainKey)
    }

    static func removeLockPin() {
        Container.shared.keychainService().delete(ProfileLockRules.lockPinKeychainKey)
    }

    // MARK: - Removing a PIN (owner, 13 Nov evening)

    /// After a way out is removed (the Lock PIN, a Full profile's PIN, or a Full profile with a PIN deleted or
    /// made Restricted), PIN to leave goes off for every profile, and a notice names the profiles that had it
    /// on. A Restricted profile's PIN changes nothing. `removal` holds the profile as it was before.
    static func pinRemoved(_ removal: PinRemoval) {
        apply([removal])
    }

    /// Every way a stored profile is deleted ends here (`UserState.delete`, `ServerState.delete`), so Who's
    /// Watching, Settings > Profiles and forgetting a server can't drift apart. `deleted` are the profiles as
    /// they were before. A deleted profile's own flag always goes: its id is stable, so adding it back must not
    /// restore the flag. A Full profile with a PIN turns PIN to leave off for everyone, with the notice.
    static func profilesDeleted(_ deleted: [ProfileSummary]) {
        apply(deleted.map(PinRemoval.profileDeleted))
    }

    /// Household profiles: way outs that a household refresh or a main account's removal took away
    /// (household profiles spec 5). The same rule as removing a PIN here.
    static func wayOutsRemoved(_ removals: [PinRemoval]) {
        apply(removals)
    }

    private static func apply(_ removals: [PinRemoval]) {
        let users = StarkfinProfileStore.users
        let current = Defaults[.starkfinPinToLeave]
        let turnedOff = ProfileLockRules.pinToLeaveTurnedOff(by: removals, pinToLeave: current, profileIDs: users.map(\.id))
        // Off everywhere clears every flag, including any left by a profile that isn't stored any more.
        let remaining = ProfileLockRules.pinToLeave(after: removals, current: current)

        if remaining != current {
            Defaults[.starkfinPinToLeave] = remaining
        }

        let usernames = turnedOff.compactMap { id in users.first { $0.id == id }?.username }
        if let notice = ProfileLockRules.pinToLeaveOffNotice(usernames: usernames) {
            Notifications[.starkfinPinToLeaveTurnedOff].post(notice)
        }
    }

    // MARK: - The lock

    /// Every profile, for the lock's way-out rules: a household main's PIN on this TV that the server called
    /// wrong (out of date) counts only while the server can check the main's PIN (fix round 2, N1).
    static var wayOutSummaries: [ProfileSummary] {
        StarkfinProfileStore.users.map { user in
            let summary = user.starkfinProfileSummary
            guard summary.hasPin, user.starkfinPinIsOutdated else { return summary }

            return ProfileSummary(
                id: summary.id,
                type: summary.type,
                isAdministrator: summary.isAdministrator,
                hasPin: HouseholdMainPinRules.countsAsWayOut(
                    hasPin: true,
                    isOutdated: true,
                    followsServer: StarkfinHouseholdMainPin.serverMain(of: user) != nil
                ),
                isNew: summary.isNew
            )
        }
    }

    /// Whether a lock could be undone: a Lock PIN, or a Full profile with a PIN. Every check that a lock may
    /// start or stay goes through this.
    static var canLock: Bool {
        // Household profiles: a Full household profile's server PIN is a way out too (spec 5).
        HouseholdLockRules.canLock(
            hasLockPin: hasLockPin,
            profiles: wayOutSummaries,
            serverPinWayOuts: StarkfinHouseholdLock.serverPinWayOuts()
        )
    }

    /// The lock in force. A lock whose profile is gone, or with no way out left, ends here (ruling R3).
    static func activeLock() -> ProfileLock? {
        guard let stored = Defaults[.starkfinProfileLock] else { return nil }

        let active = ProfileLockRules.activeLock(
            stored,
            storedProfileIDs: StarkfinProfileStore.users.map(\.id),
            hasWayOut: canLock
        )

        if active == nil {
            Defaults[.starkfinProfileLock] = nil
        }

        return active
    }

    static func lockedUser(_ lock: ProfileLock) -> UserState? {
        StarkfinProfileStore.users.first { $0.id == lock.profileID }
    }

    /// What `UserSessionManager.start()` stores as the launch sign-in: the locked profile, or nobody (Who's
    /// Watching). A lock that can't hold ends.
    static func launchSignInState() -> UserSessionState {
        let launch = ProfileLockRules.launch(
            lock: Defaults[.starkfinProfileLock],
            storedProfileIDs: StarkfinProfileStore.users.map(\.id),
            hasWayOut: canLock
        )

        switch launch {
        case let .lockedProfile(id):
            return .signedIn(userID: id)
        case .whosWatching:
            Defaults[.starkfinProfileLock] = nil
            return .signedOut
        }
    }

    /// After a sign-in (ruling R2): a Restricted profile with PIN to leave on is locked, when a way out
    /// exists. A lock in force is left alone.
    static func startIfNeeded(signedInUserID: String?) {
        let profiles = wayOutSummaries
        guard let signedInUserID, let profile = profiles.first(where: { $0.id == signedInUserID }) else { return }

        let current = Defaults[.starkfinProfileLock]
        let lock = HouseholdLockRules.lockAfterSignIn(
            of: profile,
            current: current,
            pinToLeave: Defaults[.starkfinPinToLeave],
            hasLockPin: hasLockPin,
            profiles: profiles,
            serverPinWayOuts: StarkfinHouseholdLock.serverPinWayOuts()
        )

        if lock != current {
            Defaults[.starkfinProfileLock] = lock
            // The TV locking ends the PIN grace in Settings (owner, 16 Nov).
            if lock != nil {
                StarkfinPinGrace.endAll()
            }
        }
    }

    /// Settings > Profiles > Lock this TV to…: switches to `user` (without its PIN: a Full profile is
    /// choosing, ruling R4) and locks it until someone unlocks it. Nothing changes if it can't be locked.
    /// A household profile opens through `/switch` instead, asking its PIN if it has one (household plan D2).
    @MainActor
    static func lockThisTV(
        to user: UserState,
        userSessionManager: UserSessionManager,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws {
        let profiles = wayOutSummaries
        guard let profile = profiles.first(where: { $0.id == user.id }),
              let lock = HouseholdLockRules.oneOffLock(
                  to: profile,
                  hasLockPin: hasLockPin,
                  profiles: profiles,
                  serverPinWayOuts: StarkfinHouseholdLock.serverPinWayOuts()
              )
        else {
            throw ErrorMessage(L10n.unknownError)
        }

        if user.starkfinIsHouseholdProfile {
            // Already signed in as it (P2): no `/switch` and no PIN again (final review M9).
            let isSignedIn = Container.shared.currentUserSession().map { HouseholdRules.sameID($0.user.id, user.id) } ?? false

            if !isSignedIn {
                guard let tile = StarkfinHouseholdStore.tile(forProfileID: user.id, serverID: user.serverID),
                      let server = StarkfinHouseholdStore.server(for: user)
                else {
                    throw ErrorMessage(HouseholdCopy.cannotOpenHere)
                }

                try await StarkfinHouseholdOpener.open(
                    tile,
                    server: server,
                    authenticationAction: authenticationAction,
                    userSessionManager: userSessionManager
                )
            }
        } else {
            try await userSessionManager.signIn(userID: user.id)
        }

        Defaults[.starkfinProfileLock] = lock
        // The TV locking ends the PIN grace in Settings (owner, 16 Nov).
        StarkfinPinGrace.endAll()
    }

    /// Only the unlock prompt ends a lock.
    static func end() {
        Defaults[.starkfinProfileLock] = nil
    }

    /// The PINs the unlock prompt takes: the Lock PIN and every Full profile's PIN.
    ///
    /// Household profiles (owner, 15 Nov): `serverFirst` are the household mains whose PIN is checked on
    /// Homestead first (`StarkfinHouseholdMainPin.lockMains`). Their 4-digit PINs on this TV are left out here
    /// and only used when the server gives no answer (`serverFirstFallbackPins`).
    static func unlockCandidates(serverFirst: [UserState] = []) -> [String] {
        let keychain = Container.shared.keychainService()
        let fullProfilePins = StarkfinProfileStore.users
            .filter { $0.starkfinProfileType == .full && $0.starkfinHasPin }
            // A PIN the server called wrong never unlocks here, whatever the main's state now (fix round 2, N1).
            .filter { HouseholdMainPinRules.unlocksLocally(isOutdated: $0.starkfinPinIsOutdated) }
            .filter { user in
                !serverFirst.contains { $0.id == user.id }
                    || !HouseholdMainPinRules.isServerFirstLockPin(keychain.get("\(user.id)-pin") ?? "")
            }
            .map { keychain.get("\($0.id)-pin") }

        return ProfileLockRules.unlockCandidates(lockPin: lockPin, fullProfilePins: fullProfilePins)
    }

    /// The PINs on this TV of `serverFirst` that `unlockCandidates(serverFirst:)` left out, by account.
    static func serverFirstFallbackPins(_ serverFirst: [UserState]) -> [String: String] {
        var pins: [String: String] = [:]
        for user in serverFirst {
            if let pin = StarkfinHouseholdMainPin.storedPin(of: user), HouseholdMainPinRules.isServerFirstLockPin(pin) {
                pins[user.id] = pin
            }
        }
        return pins
    }
}
