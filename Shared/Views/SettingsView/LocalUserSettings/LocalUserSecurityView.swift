//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// TODO: present toast when authentication successfully changed

struct LocalUserSecurityView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Router
    private var router

    @State
    private var error: Error? = nil

    @State
    private var pinHint: String = ""

    @State
    private var signInPolicy: LocalUserAccessPolicy = .none

    #if os(tvOS)
    // Starkfin: only a Full profile sets its own PIN; a Restricted one's is set in Settings > Profiles. Only
    // Full profiles reach this page, so it starts true (no flash) and is checked on first appear.
    @State
    private var starkfinCanSetOwnPin = true
    // Starkfin household profiles: a household main's PIN is the household PIN, and this TV's switch decides
    // whether opening the account asks for it (owner, 15 Nov).
    @State
    private var starkfinIsHouseholdMain = false
    @State
    private var starkfinOpensWithPin = false
    /// A household PIN here or on the server: a household main with none on this TV still changes it.
    @State
    private var starkfinHouseholdHasPin = false
    @State
    private var starkfinSwitchError: Error?
    #endif

    @StateObject
    private var viewModel = LocalUserSecurityViewModel()

    #if os(iOS)
    // Starkfin: iOS only. tvOS sets, changes and removes the PIN from its rows, without Save (NER-941).
    @MainActor
    private func performSaveSecurityPolicy() async {
        guard let authenticationAction else {
            return
        }

        do {
            let user = try viewModel.requireUserSession().user
            let oldPolicy = user.accessPolicy

            let oldEvaluatedPolicy = try await authenticationAction(
                policy: oldPolicy,
                reason: oldPolicy.authenticateReason(user: user)
            )

            if let oldPinPolicy = oldEvaluatedPolicy as? PinEvaluatedUserAccessPolicy {
                try viewModel.check(oldPin: oldPinPolicy.pin)
            }

            let newEvaluatedPolicy = try await authenticationAction(
                policy: signInPolicy,
                reason: signInPolicy.createReason(user: user)
            )

            try viewModel.set(
                newPolicy: signInPolicy,
                newPin: (newEvaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin ?? "",
                newPinHint: signInPolicy == .requirePin ? pinHint : ""
            )

            router.dismiss()
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            self.error = error
        }
    }
    #endif

    var body: some View {
        Form(systemImage: "lock.fill") {
            securitySection

            #if os(tvOS)
            // Starkfin household profiles: "Ask for household PIN to open this account" (owner, 15 Nov).
            if starkfinIsHouseholdMain, starkfinCanSetOwnPin {
                starkfinOpenSwitchSection
            }
            #endif

            // Starkfin: a Restricted profile can't change its hint (owner, 13 Nov evening).
            if signInPolicy == .requirePin, starkfinShowsHint {
                Section {
                    #if os(iOS)
                    TextField(L10n.hint, text: $pinHint)
                    #else
                    StateAdapter(initialValue: (isPresented: false, hint: pinHint)) { alert in
                        ChevronButton(L10n.hint, content: pinHint) {
                            alert.isPresented.wrappedValue = true
                        }
                        .alert(L10n.hint, isPresented: alert.isPresented) {
                            TextField(L10n.hint, text: alert.hint)

                            Button(L10n.save) {
                                pinHint = alert.hint.wrappedValue
                                // Starkfin: saved straight away; there's no Save button (NER-941).
                                viewModel.userSession?.user.pinHint = pinHint
                            }

                            Button(L10n.cancel, role: .cancel) {}
                        } message: {
                            Text(L10n.setPinHintDescription)
                        }
                    }
                    #endif
                } header: {
                    Text(L10n.hint)
                } footer: {
                    Text(L10n.setPinHintDescription)
                }
            }
        }
        .animation(.linear, value: signInPolicy)
        .navigationTitle(L10n.security)
        .onFirstAppear {
            guard let user = viewModel.userSession?.user else { return }

            signInPolicy = user.accessPolicy
            pinHint = user.pinHint
            #if os(tvOS)
            // Starkfin: whether this profile may change its PIN.
            starkfinCanSetOwnPin = ProfileTypeRules.canSetOwnPin(user.starkfinProfileSummary)
            starkfinIsHouseholdMain = user.starkfinIsHouseholdMain
            starkfinOpensWithPin = user.starkfinOpensWithPin
            starkfinHouseholdHasPin = user.starkfinIsHouseholdMain && user.starkfinHasOwnPin
            #endif
        }
        #if os(iOS)
        // Starkfin: tvOS sets, changes and removes the PIN from its rows, without Save (NER-941).
        .topBarTrailing {
            if let user = viewModel.userSession?.user {
                let isChangingPIN = signInPolicy == .requirePin && signInPolicy == user.accessPolicy

                let saveAction: () -> Void = {
                    Task { @MainActor in
                        await performSaveSecurityPolicy()
                    }
                }

                Group {
                    if #available(iOS 26, *), !isChangingPIN {
                        Button(L10n.save, role: .confirm, action: saveAction)
                    } else {
                        Button(isChangingPIN ? L10n.changePin : L10n.save, action: saveAction)
                            .backport
                            .buttonStyle(.glassProminent)
                            .controlSize(.small)
                    }
                }
            }
        }
        #endif
        .errorMessage($error)
    }

    private var securitySection: some View {
        Section(starkfinSectionTitle) {
            #if os(iOS)
            Picker(L10n.security, selection: $signInPolicy)
            #else
            // Starkfin: Set PIN, or Change PIN and Remove PIN, each acting straight away, like the Lock PIN
            // row (NER-941). A Restricted profile only sees whether it has one (owner, 13 Nov evening).
            if !starkfinCanSetOwnPin {
                LabeledContent(L10n.pin, value: signInPolicy == .requirePin ? "On" : "Off")
                    .focusable()
            } else if signInPolicy == .requirePin || starkfinHouseholdHasPin {
                // Starkfin household profiles: a household main's PIN is the household PIN, which may be only on
                // the server so far (owner, 15 Nov).
                Button(starkfinIsHouseholdMain ? HouseholdCopy.changeHouseholdPin : "Change PIN") {
                    Task { @MainActor in
                        await starkfinSetPin()
                    }
                }

                Button(starkfinIsHouseholdMain ? HouseholdCopy.removeHouseholdPin : "Remove PIN", role: .destructive) {
                    Task { @MainActor in
                        await starkfinRemovePin()
                    }
                }
            } else {
                Button(starkfinIsHouseholdMain ? HouseholdCopy.setHouseholdPin : "Set PIN") {
                    Task { @MainActor in
                        await starkfinSetPin()
                    }
                }
            }
            #endif
        } footer: {
            Text(starkfinSectionFooter)
        } learnMore: {
            // Starkfin household profiles: a household main's PIN is the household PIN, and opening the account
            // with it is this TV's switch (owner, 15 Nov), so upstream's choices are replaced for it.
            ForEach(starkfinLearnMoreRows, id: \.title) { row in
                Optional(LabeledContent(row.title, value: row.value))
            }
        }
    }

    /// Starkfin: upstream's explanation of each choice, or a household main's household PIN and switch.
    private var starkfinLearnMoreRows: [StarkfinLearnMoreRow] {
        #if os(tvOS)
        if starkfinIsHouseholdMain {
            return [
                .init(title: HouseholdCopy.householdPinTitle, value: HouseholdCopy.householdPinExplanation),
                .init(title: HouseholdCopy.openSwitchTitle, value: HouseholdCopy.openSwitchFooter),
            ]
        }
        return [
            .init(title: LocalUserAccessPolicy.none.displayTitle, value: L10n.saveUserWithoutAuthDescription),
            .init(title: LocalUserAccessPolicy.requirePin.displayTitle, value: L10n.requirePinDescription),
        ]
        #else
        return [
            .init(title: LocalUserAccessPolicy.none.displayTitle, value: L10n.saveUserWithoutAuthDescription),
            .init(title: LocalUserAccessPolicy.requireDeviceAuthentication.displayTitle, value: L10n.requireDeviceAuthDescription),
            .init(title: LocalUserAccessPolicy.requirePin.displayTitle, value: L10n.requirePinDescription),
        ]
        #endif
    }

    /// Starkfin household profiles: a household main's section is the household PIN, with its explanation
    /// (owner, 15 Nov). Every other account's is as before.
    private var starkfinSectionTitle: String {
        #if os(tvOS)
        starkfinIsHouseholdMain ? HouseholdCopy.householdPinTitle : L10n.security
        #else
        L10n.security
        #endif
    }

    private var starkfinSectionFooter: String {
        #if os(tvOS)
        starkfinIsHouseholdMain ? HouseholdCopy.householdPinExplanation : L10n.additionalSecurityAccessDescription
        #else
        L10n.additionalSecurityAccessDescription
        #endif
    }

    /// Starkfin: a Restricted profile can't change its hint either (owner, 13 Nov evening).
    private var starkfinShowsHint: Bool {
        #if os(tvOS)
        starkfinCanSetOwnPin
        #else
        true
        #endif
    }

    #if os(tvOS)

    // MARK: - Starkfin: the PIN without Save (NER-941)

    /// The old PIN, at its stored length, under the wrong-PIN limit (NER-862), and where it was checked.
    /// `.notAsked` while there's none.
    @MainActor
    private func starkfinCheckOldPin(
        of user: UserState,
        authenticationAction: LocalUserAuthenticationAction
    ) async throws -> ConfirmedMainPin {
        // Starkfin household profiles: a household main account's PIN is checked on the server, and the PIN on
        // this TV follows it, so the old PIN sent to Homestead is the server's (owner, 15 Nov).
        if let confirmed = try await StarkfinHouseholdMainPin
            .confirmMainPin(user, reason: nil, authenticationAction: authenticationAction)
        {
            return confirmed
        }

        let oldPolicy = user.accessPolicy
        guard oldPolicy != .none else { return .notAsked }

        // Skipped during the account's grace in Settings (owner, 16 Nov).
        if let kept = StarkfinPinGrace.reuse(for: user) {
            return kept
        }

        // A profile waiting out the wrong-PIN limit isn't asked for its old PIN (NER-862).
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

    /// Sets the PIN, or changes it after the old one (at its stored length), to a new 4-digit PIN entered
    /// twice (owner, 15 Nov). The hint is kept. A household main's household PIN changes on Homestead first,
    /// and here only once Homestead has taken it (owner, 15 Nov).
    @MainActor
    private func starkfinSetPin() async {
        guard let authenticationAction else { return }

        do {
            let user = try viewModel.requireUserSession().user
            guard starkfinCanSetOwnPin else { throw ErrorMessage(L10n.unknownError) }

            let confirmed = try await starkfinCheckOldPin(of: user, authenticationAction: authenticationAction)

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
                try viewModel.set(newPolicy: .requirePin, newPin: pin, newPinHint: pinHint)
                // Starkfin household profiles: a new PIN here is no longer out of date (fix round 1, I2).
                user.starkfinPinIsOutdated = false
                starkfinFollowOrdinaryPin(of: user, hasPin: true)
                // The PIN kept from the grace is the old one (owner, 16 Nov).
                StarkfinPinGrace.end(accountID: user.id)
            }

            signInPolicy = .requirePin
            starkfinOpensWithPin = user.starkfinOpensWithPin
            starkfinHouseholdHasPin = user.starkfinIsHouseholdMain && user.starkfinHasOwnPin
            UIDevice.feedback(.success)
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            self.error = error
        }
    }

    /// Removes the PIN after the old one. A Full profile's PIN going turns PIN to leave off for every
    /// profile, with a notice naming them (NER-935, owner, 13 Nov evening). A household's PIN can't be removed
    /// while it has profiles (owner, 15 Nov).
    @MainActor
    private func starkfinRemovePin() async {
        guard let authenticationAction else { return }

        do {
            let user = try viewModel.requireUserSession().user
            guard starkfinCanSetOwnPin else { throw ErrorMessage(L10n.unknownError) }
            guard HouseholdOpenPinRules.allowsRemovingPin(
                record: StarkfinHouseholdStore.record(for: user.id),
                isAdministrator: user.data.policy?.isAdministrator == true,
                isHouseholdProfile: user.starkfinIsHouseholdProfile
            ) else {
                throw ErrorMessage(HouseholdCopy.householdPinRequired)
            }

            let before = user.starkfinProfileSummary

            let confirmed = try await starkfinCheckOldPin(of: user, authenticationAction: authenticationAction)

            try await StarkfinHouseholdPinSync.changeMainPin(
                user,
                confirmed: confirmed,
                newPin: nil,
                authenticationAction: authenticationAction
            ) {
                try viewModel.set(newPolicy: .none, newPin: "", newPinHint: "")
                // Starkfin household profiles: no PIN, so nothing out of date (fix round 1, I2).
                user.starkfinPinIsOutdated = false
                StarkfinProfileLockStore.pinRemoved(.profilePin(before))
                starkfinFollowOrdinaryPin(of: user, hasPin: false)
                StarkfinPinGrace.end(accountID: user.id)
            }

            signInPolicy = .none
            pinHint = ""
            starkfinOpensWithPin = user.starkfinOpensWithPin
            starkfinHouseholdHasPin = user.starkfinIsHouseholdMain && user.starkfinHasOwnPin
            UIDevice.feedback(.success)
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            self.error = error
        }
    }

    /// Starkfin household profiles: an ordinary account's switch follows its own PIN, so one that opens with
    /// its PIN keeps doing so if it becomes a household (owner, 15 Nov). A household main's is its own.
    private func starkfinFollowOrdinaryPin(of user: UserState, hasPin: Bool) {
        // Chosen here, deliberately: not a sign-in-screen PIN to drop (fix round 1, I3).
        user.starkfinPinChosenAtSignIn = false

        guard !user.starkfinIsHouseholdMain else { return }

        user.starkfinOpenPinSwitch = HouseholdOpenPinRules.afterOrdinaryPinChange(user.starkfinOpenPinSwitch, hasPin: hasPin)
    }

    // MARK: - Starkfin household profiles: the switch to open with the household PIN (owner, 15 Nov)

    private var starkfinOpenSwitchSection: some View {
        Section {
            Toggle(HouseholdCopy.openSwitchTitle, isOn: Binding(
                get: { starkfinOpensWithPin },
                set: { isOn in
                    Task { @MainActor in
                        await starkfinSetOpensWithPin(isOn)
                    }
                }
            ))
            .errorMessage($starkfinSwitchError)
        } footer: {
            Text(HouseholdCopy.openSwitchFooter)
        }
    }

    /// Stored on this TV only, never on the server. Turning it off asks for the household PIN; turning it on
    /// doesn't.
    @MainActor
    private func starkfinSetOpensWithPin(_ isOn: Bool) async {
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
            starkfinOpensWithPin = isOn
            Notifications[.starkfinHouseholdDidChange].post(user.id)
        } catch is CancellationError {
            return
        } catch {
            UIDevice.feedback(.error)
            starkfinSwitchError = error
        }
    }
    #endif
}

/// Starkfin: one row of the Security section's learn-more panel.
private struct StarkfinLearnMoreRow: Hashable {
    let title: String
    let value: String
}
