//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Profiles/StarkfinSignOut.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import SwiftUI

/// The Sign out row and its confirmation, as on the Apple TV (the view part of
/// `Swiftfin tvOS/Starkfin/Profiles/StarkfinSignOut.swift`): a plain red row. Shown only while
/// `StarkfinSignOut.isAvailable`. The checks and the removal are the copied `StarkfinSignOut`.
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
        Button(SignOutRules.title, role: .destructive) {
            requestSignOut()
        }
        .foregroundStyle(Color.red)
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
