//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinSignOut.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import Logging
import StarkfinKit
import SwiftUI

/// Sign out (owner TV test 16 Nov): the signed-in profile's sign-in leaves this TV, exactly as deleting it from
/// Who's Watching does (`UserState.delete`): its PIN to leave cleanup, the profile-lock notices and household
/// cleanup all run. The last Full profile takes every other profile with it (`SignOutRules`). Then Who's
/// Watching shows, or the no-profiles screen when none are left.
@MainActor
enum StarkfinSignOut {

    private static let logger = Logger.swiftfin()

    /// What the confirmation shows and who leaves, read once the checks have passed.
    struct Plan: Identifiable {
        let user: UserState
        /// In removal order (`SignOutRules.removalOrder`): the signing-out profile goes after them.
        let alsoSigningOut: [UserState]
        let message: String
        /// `.signOut` alone, `.signOutTakingOthers` when others leave too (fix rounds 1 and 2).
        let gate: ProfileChange

        var id: String {
            user.id
        }
    }

    /// Whether the signed-in profile sees Sign out: a Full profile, or any profile while none on this TV is Full.
    static func isAvailable(for user: UserState?) -> Bool {
        guard let user else { return false }

        return SignOutRules.canSignOut(
            user.id,
            isHouseholdProfile: user.starkfinIsHouseholdProfile,
            in: StarkfinProfileStore.typeRuleSummaries
        )
    }

    /// The checks before the confirmation: a locked profile's unlock PIN (signing out would end the lock), then
    /// the gate. Alone, a household main gives its household PIN when it has one; taking other profiles along
    /// asks the PIN deleting them would, but never makes a household main set one (fix rounds 1 and 2). Throws a message, or
    /// `CancellationError` on Cancel. Returns the plan to confirm.
    static func check(_ user: UserState, authenticationAction: LocalUserAuthenticationAction?) async throws -> Plan {
        if SignOutRules.asksUnlockFirst(user.id, lockedProfileID: StarkfinProfileLockStore.activeLock()?.profileID) {
            try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)
        }

        // A household main's record is refreshed first, so whether it has a household PIN is current (fix round 1, M3).
        if StarkfinHouseholdStore.record(for: user.id) != nil {
            _ = await StarkfinHouseholdStore.refresh(accountID: user.id)
        }

        let plan = plan(for: user)

        try await StarkfinHouseholdGate.confirm(
            plan.gate,
            by: user,
            reason: "Enter your PIN to sign out of \(user.username)",
            authenticationAction: authenticationAction
        )

        return plan
    }

    /// Who leaves and what the confirmation says. Household profiles aren't listed: they leave with their main
    /// account, which names them (`SignOutRules.alsoSigningOut`).
    static func plan(for user: UserState) -> Plan {
        let profiles = StarkfinProfileStore.users
        let leaving = SignOutRules.alsoSigningOut(user.id, in: profiles.map { profile in
            SignOutAccount(
                summary: profile.starkfinProfileSummary,
                name: profile.username,
                householdProfileNames: StarkfinHouseholdRemoval.householdProfileNames(of: profile),
                isHouseholdProfile: profile.starkfinIsHouseholdProfile
            )
        })
        let order = SignOutRules.removalOrder(user.id, alsoSigningOut: leaving).dropLast()

        return Plan(
            user: user,
            alsoSigningOut: order.compactMap { id in profiles.first { $0.id == id } },
            // iOS: names this iPhone or iPad, not the Apple TV (plan ruling R7).
            message: StarkfinDevice.wording(SignOutRules.message(
                name: user.username,
                householdProfileNames: StarkfinHouseholdRemoval.householdProfileNames(of: user),
                alsoSigningOut: leaving
            )),
            gate: SignOutRules.gate(alsoSigningOut: leaving)
        )
    }

    /// Removes each profile as Who's Watching's Delete does: the others first, while this session stays open, so
    /// a failure stops with nothing else changed and throws `SignOutRules.partialFailureMessage` (fix round 1, M1).
    /// Then this session signs out, so it never holds a removed sign-in, and this profile goes last (M2). A lock
    /// on this profile was unlocked by `check`, and ends here.
    static func perform(_ plan: Plan, userSessionManager: UserSessionManager) async throws {
        for user in plan.alsoSigningOut {
            do {
                try user.delete()
                Notifications[.starkfinDidDeleteProfile].post(user.id)
            } catch {
                logger.error(
                    "Couldn't remove a profile while signing out",
                    metadata: ["error": .string(error.localizedDescription)]
                )
                throw ErrorMessage(SignOutRules.partialFailureMessage)
            }
        }

        if StarkfinProfileLockStore.activeLock()?.profileID == plan.user.id {
            StarkfinProfileLockStore.end()
        }

        await userSessionManager.signOut(reason: .explicit)

        do {
            try plan.user.delete()
            Notifications[.starkfinDidDeleteProfile].post(plan.user.id)
        } catch {
            logger.error(
                "Couldn't remove the signed-out profile",
                metadata: ["error": .string(error.localizedDescription)]
            )
            // Settings has gone with the session, so the message shows over Who's Watching.
            Notifications[.starkfinHouseholdNotice].post(SignOutRules.partialFailureMessage)
            return
        }

        UIDevice.feedback(.success)
    }
}

// iOS: the Sign out row and its confirmation are a screen part, rewritten for touch in
// Swiftfin/Starkfin/Screens/StarkfinSignOutButton.swift.
