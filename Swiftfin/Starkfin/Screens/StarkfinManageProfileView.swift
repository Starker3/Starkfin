//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Profiles/StarkfinManageProfileView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import SwiftUI

/// A profile's page in Settings > Profiles on iOS, as on the Apple TV (started from its view of the same name):
/// its type, PIN to leave, its PIN and Delete, each behind the one gate (`StarkfinHouseholdGate`).
struct StarkfinManageProfileView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    /// Restricted profiles with PIN to leave on (NER-935).
    @Default(.starkfinPinToLeave)
    private var pinToLeave

    @Router
    private var router

    @State
    private var error: Error?
    @State
    private var isConfirmingDelete = false
    @State
    private var isConfirmingPinReset = false
    /// PIN to leave waiting for a Lock PIN to be set first (NER-935).
    @State
    private var lockPinFirst: StarkfinLockTurnOnRequest?
    /// Mirrors the stored values, which this page changes.
    @State
    private var hasPin: Bool
    /// Its PIN here is a leftover that isn't 4 digits, until it's changed (NER-1041).
    @State
    private var pinIsLegacy: Bool
    /// `nil` while the profile hasn't chosen yet, so picking either type, Restricted included, stores it.
    @State
    private var type: ProfileType?
    /// Starkfin household profiles: a household main, whose PIN is its household PIN (fix round 1, I1).
    private let targetIsHouseholdMain: Bool
    private let targetHasHouseholdPin: Bool

    private let currentUserID: String?
    private let onChange: () -> Void
    private let server: ServerState?
    private let user: UserState

    init(user: UserState, onChange: @escaping () -> Void) {
        self.user = user
        self.onChange = onChange
        self.currentUserID = Container.shared.currentUserSession()?.user.id
        self.server = StoredValues[.Server.servers].first { $0.id == user.serverID }
        _hasPin = State(initialValue: user.starkfinHasPin)
        _pinIsLegacy = State(initialValue: StarkfinLegacyPin.isLegacy(user))
        self.targetIsHouseholdMain = user.starkfinIsHouseholdMain
        self.targetHasHouseholdPin = user.starkfinIsHouseholdMain && user.starkfinHasOwnPin
        _type = State(initialValue: user.starkfinIsNewProfile ? nil : (user.starkfinProfileType ?? .default))
    }

    var body: some View {
        // Read once per body: each summary reads the keychain and decodes the stored user. Household profiles
        // don't count towards the last Full profile (household ruling P6).
        let summaries = StarkfinProfileStore.typeRuleSummaries
        let canMakeRestricted = ProfileTypeRules.canChangeType(
            of: user.id,
            to: .restricted,
            in: summaries,
            currentUserID: currentUserID
        )

        return Form {
            // The avatar and name, as the Apple TV's side image (PlatformForm doesn't show `image:` on iOS).
            Section {
                VStack(spacing: 12) {
                    if let server {
                        StarkfinAvatar(user: user, server: server, size: 120)
                    }

                    Text(user.username)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundStyle(StarkfinTheme.text)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            typeSection(canMakeRestricted: canMakeRestricted)

            if type == .restricted {
                pinToLeaveSection
            }

            pinSection

            if ProfileTypeRules.canDelete(user.id, in: summaries, currentUserID: currentUserID),
               !StarkfinHouseholdRemoval.hasSignedInHouseholdProfile(user)
            { // Starkfin household profiles
                Section {
                    Button(L10n.delete, role: .destructive) {
                        confirm(.deleteProfile, reason: "Enter your PIN to delete \(user.username)") {
                            isConfirmingDelete = true
                        }
                    }
                }
            }
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationTitle(user.username)
        .alert(L10n.delete, isPresented: $isConfirmingDelete) {
            Button(L10n.delete, role: .destructive) {
                delete()
            }
        } message: {
            // Household profiles: removing a main account names the profiles that go with it (spec 7).
            Text(verbatim: StarkfinDevice.wording(HouseholdCopy.removeMainMessage(
                main: user.username,
                profileNames: StarkfinHouseholdRemoval.householdProfileNames(of: user)
            ) ?? L10n.deleteUserSingleConfirmation(user.username)))
        }
        .alert("Reset PIN", isPresented: $isConfirmingPinReset) {
            Button(L10n.reset, role: .destructive) {
                resetPin()
            }
        } message: {
            Text(ProfileTypeRules.resetPinMessage(username: user.username, type: type))
        }
        .starkfinSetLockPinFirst($lockPinFirst, error: $error, onLockPinSet: onChange)
        .errorMessage($error)
    }

    // MARK: - Type

    private func typeSection(canMakeRestricted: Bool) -> some View {
        Section {
            if type == .full, !canMakeRestricted {
                LabeledContent("Profile type", value: ProfileType.full.title)
            } else {
                // Starts on "Not chosen yet" for a profile that hasn't chosen, as its row in Settings >
                // Profiles does, so Restricted is a change too (NER-867 L3).
                Picker("Profile type", selection: Binding(
                    get: { type },
                    set: { newValue in
                        if let newValue {
                            choose(newValue)
                        }
                    }
                )) {
                    if type == nil {
                        Text("Not chosen yet")
                            .tag(ProfileType?.none)
                    }

                    ForEach(ProfileType.allCases) { option in
                        Text(option.title)
                            .tag(Optional(option))
                    }
                }
            }
        } header: {
            Text("Profile type")
        } footer: {
            if type == .full, !canMakeRestricted {
                Text(ProfileTypeRules.lastFullProfileNotice)
            } else {
                Text((type ?? .default).summary)
            }
        }
    }

    /// Stores the choice. Making a profile Full asks for the signed-in profile's PIN first (NER-797); the
    /// menu keeps showing the old type until it's given.
    private func choose(_ newValue: ProfileType) {
        guard newValue != type else { return }
        guard newValue == .full else {
            // Starkfin household profiles: a household main is asked for its household PIN (fix round 1, C1).
            confirm(.makeRestricted, reason: "Enter your PIN to make \(user.username) a Restricted profile") {
                store(newValue)
            }
            return
        }

        confirm(.makeFull, reason: "Enter your PIN to make \(user.username) a Full profile") {
            store(.full)
        }
    }

    /// Making a Full profile with a PIN Restricted removes a way out of a lock, so PIN to leave goes off for
    /// every profile, with a notice (NER-935, controller's addition to rule 3).
    private func store(_ newValue: ProfileType) {
        let before = user.starkfinProfileSummary

        type = newValue
        user.starkfinProfileType = newValue
        // A Full profile's choice stands, so the profile isn't asked again at its next sign-in.
        user.starkfinIsNewProfile = false

        if newValue == .restricted {
            StarkfinProfileLockStore.pinRemoved(.madeRestricted(before))
        }

        // A change of type turns Open straight into off (NER-956).
        StarkfinOpenStraightInto.revalidate()
        onChange()
    }

    /// Runs `action` once the one gate has passed (`StarkfinHouseholdGate`, fix round 1, C1): a household main
    /// gives its household PIN before every change here, whatever its open switch says; any other Full profile
    /// re-enters its PIN where it did before, or nothing without one. A wrong PIN or a wait shows its message;
    /// Cancel does nothing.
    private func confirm(_ change: ProfileChange, reason: String, then action: @escaping () -> Void) {
        Task { @MainActor in
            do {
                try await StarkfinHouseholdGate.confirm(change, reason: reason, authenticationAction: authenticationAction)

                action()
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    // MARK: - PIN to leave (NER-935)

    /// Restricted profiles only. Once on, picking this profile locks it, and leaving needs a parent's PIN or
    /// the Lock PIN. Turning it on runs the turn-on check first (owner, 13 Nov evening): the Lock PIN, else
    /// your own PIN, else setting a Lock PIN; it stays off until that's done. Turning it off never asks
    /// (ruling R8), and doesn't end a lock in progress; it only stops the next one.
    private var pinToLeaveSection: some View {
        let isOn = pinToLeave.contains(user.id)

        return Section {
            Toggle("PIN to leave", isOn: Binding(
                get: { isOn },
                set: { newValue in
                    if newValue {
                        turnOnPinToLeave()
                    } else {
                        // Starkfin household profiles: never asked before (R8), but a household main is asked
                        // for its household PIN (fix round 1, C1).
                        confirm(.pinToLeaveOff, reason: "Enter your PIN to turn off PIN to leave for \(user.username)") {
                            pinToLeave.remove(user.id)
                        }
                    }
                }
            ))
        }
    }

    private func turnOnPinToLeave() {
        StarkfinProfileLockPrompt.turnOn(
            StarkfinLockTurnOnRequest(target: .pinToLeave(username: user.username)) {
                pinToLeave.insert(user.id)
            },
            authenticationAction: authenticationAction,
            needsLockPin: { lockPinFirst = $0 },
            failed: { error = $0 }
        )
    }

    // MARK: - PIN

    /// A Restricted profile's PIN is set and changed here, with no old PIN: the Full profile is trusted (owner,
    /// 13 Nov evening). Any profile's PIN can be reset here; a Full profile sets its own in its own settings.
    private var pinSection: some View {
        // Starkfin household profiles: a household main's PIN is its household PIN, changed only from its own
        // Settings, on Homestead first (fix round 1, I1).
        let actions = HouseholdGateRules.managedPinActions(type: type, hasPin: hasPin, targetIsHouseholdMain: targetIsHouseholdMain)

        return Section {
            if actions.isEmpty {
                LabeledContent(
                    targetIsHouseholdMain ? HouseholdCopy.householdPinTitle : "PIN",
                    value: targetIsHouseholdMain
                        ? (targetHasHouseholdPin ? "On" : "Off")
                        : LegacyPinRules.rowValue(isOn: hasPin, isLegacy: pinIsLegacy)
                )
            }

            // A new PIN is always 4 digits (owner, 15 Nov): straight to the prompt, no length choice.
            if actions.contains(.set) {
                Button("Set PIN") {
                    confirm(.setPin, reason: "Enter your PIN to set \(user.username)'s PIN") {
                        setPin()
                    }
                }
            }

            if actions.contains(.change) {
                Button("Change PIN") {
                    confirm(.setPin, reason: "Enter your PIN to change \(user.username)'s PIN") {
                        setPin()
                    }
                }
            }

            if actions.contains(.reset) {
                Button("Reset PIN") {
                    confirm(.resetPin, reason: "Enter your PIN to reset \(user.username)'s PIN") {
                        isConfirmingPinReset = true
                    }
                }
            }
        } header: {
            Text("PIN")
        } footer: {
            if targetIsHouseholdMain {
                Text(HouseholdCopy.householdPinSetByMain(main: user.username))
            } else if hasPin, pinIsLegacy {
                // A leftover PIN that isn't 4 digits says so until it's changed (NER-1041).
                let owner: LegacyPinOwner = type == .restricted ? .profile(name: user.username) : .fullProfile(name: user.username)
                Text("\(LegacyPinRules.rowWarning(owner)) Reset PIN is for a forgotten PIN: the profile can then be chosen without one.")
            } else if hasPin {
                Text("For a forgotten PIN. The profile can then be chosen without one.")
            } else if actions.contains(.set) {
                Text("Asked for when \(user.username) is chosen in Who's Watching. Only a Full profile can set it.")
            }
        }
    }

    /// A 4-digit PIN, entered twice. Stored as the profile setting its own PIN would store it, so its sign-in
    /// needs it from now on.
    private func setPin() {
        Task { @MainActor in
            do {
                guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

                let evaluatedPolicy = try await authenticationAction(
                    policy: .requirePin,
                    reason: nil,
                    pinPrompt: .new(title: PinRules.newPinPrompt(for: user.username))
                )
                guard let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin else {
                    throw ErrorMessage(L10n.unknownError)
                }

                StarkfinProfileStore.setPin(pin, of: user)
                // Starkfin household profiles: its switch follows its own PIN (fix round 1, I3).
                user.starkfinOpenPinSwitch = HouseholdOpenPinRules.afterOrdinaryPinChange(user.starkfinOpenPinSwitch, hasPin: true)
                hasPin = true
                pinIsLegacy = false
                UIDevice.feedback(.success)
                onChange()
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    /// A Full profile's PIN going turns PIN to leave off for every profile, with a notice naming them; a
    /// Restricted profile's changes nothing (`StarkfinProfileLockStore.pinRemoved`).
    private func resetPin() {
        let before = user.starkfinProfileSummary

        StarkfinProfileStore.resetPin(of: user)
        StarkfinProfileLockStore.pinRemoved(.profilePin(before))
        // Starkfin household profiles: its switch follows its own PIN (fix round 1, I3).
        user.starkfinOpenPinSwitch = HouseholdOpenPinRules.afterOrdinaryPinChange(user.starkfinOpenPinSwitch, hasPin: false)
        hasPin = false
        pinIsLegacy = false
        UIDevice.feedback(.success)
        onChange()
    }

    /// `UserState.delete` clears its PIN to leave flag, and turns PIN to leave off everywhere for a Full
    /// profile with a PIN, with a notice (NER-935).
    private func delete() {
        do {
            try user.delete()
            Notifications[.starkfinDidDeleteProfile].post(user.id)
            UIDevice.feedback(.success)
            onChange()
            router.dismiss()
        } catch {
            self.error = error
        }
    }
}

extension ProfileType: Displayable {

    var displayTitle: String {
        title
    }
}

extension NavigationRoute {

    static func starkfinManageProfile(user: UserState, onChange: @escaping () -> Void) -> NavigationRoute {
        NavigationRoute(id: "starkfinManageProfile") {
            // Its own PIN prompt: a pushed page doesn't get the Settings sheet's (plan ruling R11).
            StarkfinPinHost {
                // The app's toasts, as on the Apple TV: the app root's are under the Settings sheet (NER-952).
                StarkfinPageToasts {
                    StarkfinManageProfileView(user: user, onChange: onChange)
                }
            }
        }
    }
}
