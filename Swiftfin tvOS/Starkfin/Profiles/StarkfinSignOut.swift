//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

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
            message: SignOutRules.message(
                name: user.username,
                householdProfileNames: StarkfinHouseholdRemoval.householdProfileNames(of: user),
                alsoSigningOut: leaving
            ),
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

/// The Sign out row and its confirmation, for the signed-in profile's Settings: a plain row with red text, not
/// a second prominent button (fix round 1, M5). Shown only while `StarkfinSignOut.isAvailable`.
struct StarkfinSignOutButton: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @InjectedObject(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    @State
    private var error: Error?
    @State
    private var isChecking = false
    @State
    private var plan: StarkfinSignOut.Plan?

    var body: some View {
        Button(role: .destructive) {
            requestSignOut()
        } label: {
            StarkfinSignOutLabel()
        }
        .alert(
            SignOutRules.title,
            isPresented: Binding(
                get: { plan != nil },
                set: {
                    if !$0 {
                        plan = nil
                    }
                }
            ),
            presenting: plan
        ) { plan in
            Button(SignOutRules.signOutButton, role: .destructive) {
                Task { @MainActor in
                    do {
                        try await StarkfinSignOut.perform(plan, userSessionManager: userSessionManager)
                        router.dismiss()
                    } catch {
                        // The session stays: they can try again.
                        UIDevice.feedback(.error)
                        self.error = error
                    }
                }
            }
            Button(SignOutRules.cancelButton, role: .cancel) {}
        } message: { plan in
            Text(verbatim: plan.message)
        }
        .errorMessage($error)
    }

    private func requestSignOut() {
        guard !isChecking, let user = userSessionManager.currentSession?.user else { return }

        isChecking = true

        Task { @MainActor in
            defer { isChecking = false }

            do {
                plan = try await StarkfinSignOut.check(user, authenticationAction: authenticationAction)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }
}

/// Red text, a deeper red on the focused row's white background, where the system red washed out to pale
/// pink (fix round 1, M5).
private struct StarkfinSignOutLabel: View {

    @Environment(\.isFocused)
    private var isFocused

    var body: some View {
        Text(SignOutRules.title)
            .foregroundStyle(isFocused ? Color(red: 0.75, green: 0.05, blue: 0.1) : Color.red)
    }
}
