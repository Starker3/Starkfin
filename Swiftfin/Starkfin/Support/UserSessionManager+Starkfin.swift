//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Services/UserSession/UserSessionManager.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation

/// Starkfin for iOS: `UserSessionManager`'s Starkfin parts that don't need its private state, called from its
/// iOS branches (iOS foundation plan, ruling R8). Each mirrors a tvOS branch of `UserSessionManager.swift`.
@MainActor
extension UserSessionManager {

    /// The checks before a stored profile signs in from a link (mirrors `authenticate`'s tvOS branch):
    /// - a household main with this device's switch off opens without a PIN (owner, 15 Nov);
    /// - a household main's PIN is checked on the server, always asked (owner, 16 Nov);
    /// - a profile waiting out the wrong-PIN limit isn't asked, and its PIN counts towards the limit (NER-797).
    func starkfinAuthenticate(user: UserState, authenticationAction: LocalUserAuthenticationAction) async throws {
        if user.starkfinOpensWithoutPin {
            return
        }

        if try await StarkfinPinGrace.alwaysAsking({
            try await StarkfinHouseholdMainPin.confirmIfFollowsServer(user, reason: nil, authenticationAction: authenticationAction)
        }) != nil {
            return
        }

        guard user.accessPolicy != .none else { return }

        try StarkfinPinLimit.checkNotLockedOut(user)

        let evaluatedPolicy = try await authenticationAction(
            policy: user.accessPolicy,
            reason: user.starkfinOpenPinReason,
            pinPrompt: .existing(user)
        )

        guard let pinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy else { return }

        if let storedPin = Container.shared.keychainService().get("\(user.id)-pin") {
            try StarkfinPinLimit.verify(pinPolicy.pin, storedPin: storedPin, for: user)
            // A leftover PIN that isn't 4 digits says so (NER-1041).
            StarkfinLegacyPin.usedOwnPin(pinPolicy.pin, of: user)
        }
    }

    /// A link for a household profile opens it through `/switch` with its main account's sign-in, asking its PIN
    /// if it has one (mirrors `handleOpenURL`'s tvOS branch; household profiles spec 8). While a profile is locked,
    /// only its own links are followed.
    func starkfinOpenHouseholdLink(
        _ deepLink: DeepLink,
        authenticationAction: LocalUserAuthenticationAction
    ) async throws -> StarkfinHouseholdLink {
        guard let householdTile = StarkfinHouseholdStore.tile(forProfileID: deepLink.userID, serverID: deepLink.serverID) else {
            return .notHousehold
        }

        let profileLock = StarkfinProfileLockStore.activeLock()
        guard await starkfinAllowsLink(forProfileID: householdTile.profileID, lock: profileLock) else { return .refused }

        // A cold launch by a link for the locked household profile resumes its stored session, as any locked launch
        // does: a relaunch, not an open (household plan D2). `start()` steps aside while a link is signing in.
        if state == .initial, let profileLock, HouseholdRules.sameID(profileLock.profileID, householdTile.profileID) {
            await start()
        }

        let isSameUserSession = currentSession.map { HouseholdRules.sameID($0.user.id, householdTile.profileID) } ?? false
        if !isSameUserSession {
            guard let server = StoredValues[.Server.servers].first(where: { $0.id == deepLink.serverID }) else {
                throw DeepLinkError.missingServer(deepLink.serverID)
            }

            try await StarkfinHouseholdOpener.open(
                householdTile,
                server: server,
                authenticationAction: authenticationAction,
                userSessionManager: self
            )
        }
        return .opened
    }

    /// While a profile is locked, only its own links are followed; any other is dropped before its PIN or sign-in,
    /// with a notice (mirrors the tvOS `starkfinAllowsLink`; NER-935). The inactivity sign-out in `handleOpenURL`
    /// never runs while locked (`starkfinShouldShowWhosWatching`), so nobody was signed out for it.
    func starkfinAllowsLink(forProfileID profileID: String, lock profileLock: ProfileLock?) async -> Bool {
        guard !ProfileLockRules.allowsPlayLink(forProfileID: profileID, lock: profileLock) else { return true }

        logger.info("Refused a deep link for another profile while a profile is locked")
        StarkfinProfileLockNotice.postRefusedLink(profileLock)

        // A cold launch by the refused link still lands in the locked profile, as any locked launch does. `start()`
        // steps aside while a link is signing in, so it runs here if it hasn't.
        if state == .initial {
            await start()
        }
        return false
    }
}

/// What `starkfinOpenHouseholdLink` did with a link.
enum StarkfinHouseholdLink {

    /// Not a household profile's link: the usual path follows it.
    case notHousehold
    /// Opened, or already open: the link's item is shown.
    case opened
    /// Refused while another profile is locked.
    case refused
}
