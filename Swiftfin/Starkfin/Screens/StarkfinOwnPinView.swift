//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Views/SettingsView/LocalUserSettings/LocalUserSecurityView.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import SwiftUI

/// The signed-in profile's own PIN on iOS: Set PIN, or Change PIN and Remove PIN, each acting straight away
/// (NER-941). It replaces upstream's Security page on iOS (iOS foundation spec 3) and mirrors that page's tvOS
/// code (`Shared/Views/SettingsView/LocalUserSettings/LocalUserSecurityView.swift`):
/// - a new PIN is 4 digits, entered twice, after the old one;
/// - a household main's PIN is the household PIN, changed on Homestead first (owner, 15 Nov);
/// - a Restricted profile only sees whether it has one.
struct StarkfinOwnPinView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @State
    private var canSetOwnPin = true
    @State
    private var error: Error?
    @State
    private var householdHasPin = false
    @State
    private var isHouseholdMain = false
    @State
    private var opensWithPin = false
    @State
    private var switchError: Error?
    @State
    private var signInPolicy: LocalUserAccessPolicy = .none

    @StateObject
    private var viewModel = LocalUserSecurityViewModel()

    var body: some View {
        Form {
            Section {
                if !canSetOwnPin {
                    LabeledContent(L10n.pin, value: signInPolicy == .requirePin ? "On" : "Off")
                } else if signInPolicy == .requirePin || householdHasPin {
                    Button(isHouseholdMain ? HouseholdCopy.changeHouseholdPin : "Change PIN") {
                        Task { @MainActor in
                            await setPin()
                        }
                    }

                    Button(isHouseholdMain ? HouseholdCopy.removeHouseholdPin : "Remove PIN", role: .destructive) {
                        Task { @MainActor in
                            await removePin()
                        }
                    }
                } else {
                    Button(isHouseholdMain ? HouseholdCopy.setHouseholdPin : "Set PIN") {
                        Task { @MainActor in
                            await setPin()
                        }
                    }
                }
            } header: {
                Text(isHouseholdMain ? HouseholdCopy.householdPinTitle : L10n.pin)
            } footer: {
                Text(verbatim: isHouseholdMain ? StarkfinDevice
                    .wording(HouseholdCopy.householdPinExplanation) : "Asked for when this profile is chosen in Who's Watching.")
            }

            // "Ask for household PIN to open this account", per device (owner, 15 Nov; spec 2).
            if isHouseholdMain, canSetOwnPin {
                openSwitchSection
            }
        }
        .navigationTitle(isHouseholdMain ? HouseholdCopy.householdPinTitle : L10n.pin)
        .onFirstAppear {
            refresh()
        }
        .errorMessage($error)
    }

    private func refresh() {
        guard let user = viewModel.userSession?.user else { return }

        signInPolicy = user.accessPolicy
        canSetOwnPin = ProfileTypeRules.canSetOwnPin(user.starkfinProfileSummary)
        isHouseholdMain = user.starkfinIsHouseholdMain
        householdHasPin = user.starkfinIsHouseholdMain && user.starkfinHasOwnPin
        opensWithPin = user.starkfinOpensWithPin
    }

    /// The old PIN, at its stored length, under the wrong-PIN limit, and where it was checked. `.notAsked` while
    /// there's none. A household main's is checked on the server; skipped during the account's grace in Settings.
    private func checkOldPin(of user: UserState, authenticationAction: LocalUserAuthenticationAction) async throws -> ConfirmedMainPin {
        if let confirmed = try await StarkfinHouseholdMainPin
            .confirmMainPin(user, reason: nil, authenticationAction: authenticationAction)
        {
            return confirmed
        }

        let oldPolicy = user.accessPolicy
        guard oldPolicy != .none else { return .notAsked }

        if let kept = StarkfinPinGrace.reuse(for: user) {
            return kept
        }

        try StarkfinPinLimit.checkNotLockedOut(user)

        let promptKind = StarkfinPinGrace.kind
        let oldEvaluatedPolicy = try await authenticationAction(
            policy: oldPolicy,
            reason: user.starkfinOpenPinReason,
            pinPrompt: .existing(user)
        )

        guard let oldPinPolicy = oldEvaluatedPolicy as? PinEvaluatedUserAccessPolicy else { return .notAsked }

        try viewModel.check(oldPin: oldPinPolicy.pin)
        StarkfinPinGrace.confirmed(.thisTV(oldPinPolicy.pin), for: user, askedAs: promptKind)
        return .thisTV(oldPinPolicy.pin)
    }

    /// Sets the PIN, or changes it after the old one, to a new 4-digit PIN entered twice. A household main's
    /// household PIN changes on Homestead first, and here only once Homestead has taken it.
    private func setPin() async {
        guard let authenticationAction else { return }

        do {
            let user = try viewModel.requireUserSession().user
            guard canSetOwnPin else { throw ErrorMessage(L10n.unknownError) }

            let confirmed = try await checkOldPin(of: user, authenticationAction: authenticationAction)

            let newEvaluatedPolicy = try await authenticationAction(
                policy: .requirePin,
                reason: LocalUserAccessPolicy.requirePin.createReason(user: user),
                pinPrompt: .new(title: user.starkfinIsHouseholdMain ? HouseholdCopy.newHouseholdPinPrompt : nil)
            )
            guard let pin = (newEvaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin else {
                throw ErrorMessage(L10n.unknownError)
            }

            try await StarkfinHouseholdPinSync.changeMainPin(
                user,
                confirmed: confirmed,
                newPin: pin,
                authenticationAction: authenticationAction
            ) {
                try viewModel.set(newPolicy: .requirePin, newPin: pin, newPinHint: "")
                user.starkfinPinIsOutdated = false
                followOrdinaryPin(of: user, hasPin: true)
                StarkfinPinGrace.end(accountID: user.id)
            }

            refresh()
            UIDevice.feedback(.success)
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            self.error = error
        }
    }

    /// Removes the PIN after the old one. A Full profile's PIN going turns PIN to leave off for every profile, with
    /// a notice (NER-935). A household's PIN can't be removed while it has profiles (owner, 15 Nov).
    private func removePin() async {
        guard let authenticationAction else { return }

        do {
            let user = try viewModel.requireUserSession().user
            guard canSetOwnPin else { throw ErrorMessage(L10n.unknownError) }
            guard HouseholdOpenPinRules.allowsRemovingPin(
                record: StarkfinHouseholdStore.record(for: user.id),
                isAdministrator: user.data.policy?.isAdministrator == true,
                isHouseholdProfile: user.starkfinIsHouseholdProfile
            ) else {
                throw ErrorMessage(HouseholdCopy.householdPinRequired)
            }

            let before = user.starkfinProfileSummary
            let confirmed = try await checkOldPin(of: user, authenticationAction: authenticationAction)

            try await StarkfinHouseholdPinSync.changeMainPin(
                user,
                confirmed: confirmed,
                newPin: nil,
                authenticationAction: authenticationAction
            ) {
                try viewModel.set(newPolicy: .none, newPin: "", newPinHint: "")
                user.starkfinPinIsOutdated = false
                StarkfinProfileLockStore.pinRemoved(.profilePin(before))
                followOrdinaryPin(of: user, hasPin: false)
                StarkfinPinGrace.end(accountID: user.id)
            }

            refresh()
            UIDevice.feedback(.success)
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            self.error = error
        }
    }

    private var openSwitchSection: some View {
        Section {
            Toggle(StarkfinDevice.wording(HouseholdCopy.openSwitchTitle), isOn: Binding(
                get: { opensWithPin },
                set: { isOn in
                    Task { @MainActor in
                        await setOpensWithPin(isOn)
                    }
                }
            ))
            .errorMessage($switchError)
        } footer: {
            Text(StarkfinDevice.wording(HouseholdCopy.openSwitchFooter))
        }
    }

    /// Stored on this device only, never on the server. Turning it off asks for the household PIN; turning it on
    /// doesn't.
    private func setOpensWithPin(_ isOn: Bool) async {
        do {
            let user = try viewModel.requireUserSession().user

            if HouseholdOpenPinRules.needsPinToTurn(on: isOn) {
                try await StarkfinPinLimit.confirmOwnPin(
                    of: user,
                    reason: "Enter your household PIN to open this account without it",
                    authenticationAction: authenticationAction
                )
            }

            user.starkfinOpenPinSwitch = OpenPinSwitch(isOn: isOn, questionAsked: true)
            opensWithPin = isOn
            Notifications[.starkfinHouseholdDidChange].post(user.id)
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            switchError = error
        }
    }

    /// An ordinary account's open switch follows its own PIN, so one that opens with its PIN keeps doing so if it
    /// becomes a household (owner, 15 Nov). A household main's is its own.
    private func followOrdinaryPin(of user: UserState, hasPin: Bool) {
        user.starkfinPinChosenAtSignIn = false

        guard !user.starkfinIsHouseholdMain else { return }

        user.starkfinOpenPinSwitch = HouseholdOpenPinRules.afterOrdinaryPinChange(user.starkfinOpenPinSwitch, hasPin: hasPin)
    }
}

extension NavigationRoute {

    static var starkfinOwnPin: NavigationRoute {
        NavigationRoute(id: "starkfinOwnPin") {
            // Its own PIN prompt: a pushed page doesn't get the Settings sheet's (plan ruling R11).
            StarkfinPinHost {
                // The app's toasts: the app root's are under the Settings sheet (NER-952).
                StarkfinPageToasts {
                    StarkfinOwnPinView()
                }
            }
        }
    }
}
