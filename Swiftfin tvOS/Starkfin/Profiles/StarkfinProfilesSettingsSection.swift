//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import SwiftUI

/// Settings > Profiles, seen by Full profiles (profile types spec): every profile on the TV with its
/// type (another profile's page changes its type, sets a Restricted profile's PIN, resets a forgotten PIN
/// or deletes it; your own settings are higher up in Settings), the profile lock (NER-935), and how long
/// Starkfin can be away before Who's Watching shows again (spec 5.6). The wrong-PIN limit is with the PIN, at the top of Settings
/// (NER-806).
struct StarkfinProfilesSettingsSection: View {

    @Default(.starkfinInactivityThreshold)
    private var inactivityThreshold

    @Injected(\.currentUserSession)
    private var userSession

    @Injected(\.userSessionManager)
    private var userSessionManager

    @Router
    private var router

    /// Follows profiles being added or deleted.
    @StoredValue(.User.users)
    private var users: [UserState]

    /// Bumped by the profile page, so types and PINs shown here follow its changes.
    @State
    private var revision = 0

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    /// Whether there's a Lock PIN (NER-935).
    @State
    private var hasLockPin = StarkfinProfileLockStore.hasLockPin
    /// The Lock PIN is a leftover that isn't 4 digits, until it's changed (NER-1041).
    @State
    private var lockPinIsLegacy = StarkfinLegacyPin.isLockPinLegacy

    @State
    private var lockError: Error?

    /// Lock this TV to… waiting for a Lock PIN to be set first.
    @State
    private var lockPinFirst: StarkfinLockTurnOnRequest?

    /// The dialog opens after the menu has closed, so tvOS has no focus to return to when it ends. This
    /// puts it back on Lock this TV to… (owner's QA, 14 Nov).
    @FocusState
    private var isLockThisTVFocused: Bool

    var body: some View {
        // Read so a change on the profile page redraws the rows.
        let _ = revision

        // Household profiles are managed from their main account's Household profiles section (household plan
        // D12), so they're not listed here with Delete. The signed-in one still shows as "· You" (final review M9).
        let currentID = userSession?.user.id
        let ownProfiles = users.filter { user in
            !user.starkfinIsHouseholdProfile || currentID.map { HouseholdRules.sameID($0, user.id) } == true
        }
        // Only while Homestead is there, so the footer never points at a section that isn't shown.
        let hasHouseholdProfiles = users.contains { user in
            user.starkfinHouseholdMainID.flatMap { StarkfinHouseholdStore.record(for: $0)?.homestead } == .present
        }

        Section {
            ForEach(ownProfiles, id: \.id) { user in
                if user.id == userSession?.user.id {
                    LabeledContent(user.username, value: "\(Self.status(of: user)) · You")
                } else if StarkfinHouseholdRemoval.hasSignedInHouseholdProfile(user) {
                    // Starkfin: the signed-in household profile's main account can't be removed (no Delete).
                    LabeledContent(user.username, value: "\(Self.status(of: user)) · Signed in as a household profile")
                } else {
                    ChevronButton(user.username, content: Self.status(of: user)) {
                        router.route(to: .starkfinManageProfile(user: user) {
                            revision += 1
                        })
                    }
                }
            }
        } header: {
            Text(L10n.profiles)
        } footer: {
            Text(
                "Full profiles can change all settings and manage profiles. Restricted profiles only change their own subtitles, audio and avatar; their PIN is set on their page here."
                    + (hasHouseholdProfiles ? " Household profiles are managed from their main account's Settings." : "")
            )
        }

        // Household profiles (spec 6): only while signed in as a main account that isn't an administrator, with
        // Homestead there. Without Homestead it shows nothing (owner rule 1).
        StarkfinHouseholdSettingsSection()

        profileLockSection

        Section {
            ListRowMenu("Show Who's Watching after", selection: $inactivityThreshold)
        } header: {
            Text("Who's Watching")
        } footer: {
            Text("When Starkfin comes back after being away this long, it asks who's watching. Never during playback.")
        }
    }

    // MARK: - Profile lock (NER-935)

    /// Lock this TV to… and the Lock PIN. Choosing a profile runs the turn-on check first (owner, 13 Nov
    /// evening): the Lock PIN, else your own PIN, else setting a Lock PIN.
    private var profileLockSection: some View {
        // Read once per body: each summary reads the keychain and decodes the stored user.
        let lockableIDs = ProfileLockRules.lockableProfileIDs(StarkfinProfileStore.summaries)
        // A household profile only while Homestead is there to open it (household ruling P7).
        let lockableUsers = users.filter { user in
            lockableIDs.contains(user.id)
                && (!user.starkfinIsHouseholdProfile || StarkfinHouseholdStore.tile(forProfileID: user.id, serverID: user.serverID) != nil)
        }

        return Section {
            ListRowMenu("Lock this TV to…") {
                ForEach(lockableUsers, id: \.id) { user in
                    Button(user.username) {
                        StarkfinProfileLockPrompt.turnOn(
                            StarkfinLockTurnOnRequest(target: .lockThisTV(username: user.username)) {
                                lockThisTV(to: user)
                            },
                            authenticationAction: authenticationAction,
                            needsLockPin: askForLockPinFirst,
                            failed: { lockError = $0 }
                        )
                    }
                }
            }
            // Only with no Restricted profile to choose: there's nothing to list.
            .disabled(lockableUsers.isEmpty)
            .opacity(lockableUsers.isEmpty ? 0.5 : 1)
            .focused($isLockThisTVFocused)
            // On one row, as `lockPinRow`'s error alert is: on a Section it would go on every row.
            .starkfinSetLockPinFirst(
                $lockPinFirst,
                error: $lockError,
                onLockPinSet: {
                    hasLockPin = StarkfinProfileLockStore.hasLockPin
                    lockPinIsLegacy = StarkfinLegacyPin.isLockPinLegacy
                },
                restoreFocus: {
                    isLockThisTVFocused = true
                }
            )

            lockPinRow
        } header: {
            Text("Profile lock")
        } footer: {
            if lockPinIsLegacy {
                Text(LegacyPinRules.rowWarning(.lockPin))
            }
        }
    }

    /// How long the menu takes to close before the "Set a Lock PIN" dialog is shown.
    private static let menuDismissDelay: Duration = .milliseconds(400)

    /// Lock this TV to… is a menu item: the dialog waits for the menu to close, so tvOS has nothing else
    /// on screen to present over.
    private func askForLockPinFirst(_ request: StarkfinLockTurnOnRequest) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.menuDismissDelay)
            lockPinFirst = request
        }
    }

    /// Switches to `user` and locks it until someone unlocks it.
    private func lockThisTV(to user: UserState) {
        Task { @MainActor in
            do {
                try await StarkfinProfileLockStore.lockThisTV(
                    to: user,
                    userSessionManager: userSessionManager,
                    authenticationAction: authenticationAction
                )
                UIDevice.feedback(.success)
            } catch is CancellationError {
                // Cancel on a household profile's PIN: nothing changes, no alert.
                return
            } catch {
                UIDevice.feedback(.error)
                lockError = error
            }
        }
    }

    /// Set, changed or removed here. Setting one when there's none asks nothing first. Changing or removing
    /// it asks for your own PIN only, or nothing without one, so a forgotten Lock PIN can be reset.
    ///
    /// A new Lock PIN is always 4 digits (owner, 15 Nov): Set and Change go straight to the prompt, and Remove
    /// is its own row, as on a profile's PIN rows.
    @ViewBuilder
    private var lockPinRow: some View {
        // A leftover Lock PIN that isn't 4 digits says so until it's changed (NER-1041).
        Button(lockPinIsLegacy ? "Change Lock PIN to 4 digits" : hasLockPin ? "Change Lock PIN" : "Set Lock PIN") {
            setLockPin()
        }
        .errorMessage($lockError)
        // A profile's page can set the Lock PIN (turning PIN to leave on). On one row, like the alert.
        .onChange(of: revision) {
            hasLockPin = StarkfinProfileLockStore.hasLockPin
            lockPinIsLegacy = StarkfinLegacyPin.isLockPinLegacy
        }

        if hasLockPin {
            Button("Remove Lock PIN", role: .destructive) {
                removeLockPin()
            }
        }
    }

    private func setLockPin() {
        Task { @MainActor in
            do {
                // Starkfin household profiles: through the one gate, so a household main gives its household PIN
                // even to set a first Lock PIN (fix round 1, C1).
                if StarkfinProfileLockStore.hasLockPin {
                    try await StarkfinHouseholdGate.confirm(
                        .changeLockPin,
                        reason: ProfileLockRules.changeLockPinPrompt,
                        authenticationAction: authenticationAction
                    )
                } else {
                    try await StarkfinHouseholdGate.confirm(
                        .setLockPin,
                        reason: "Enter your PIN to set a Lock PIN",
                        authenticationAction: authenticationAction
                    )
                }

                try await StarkfinProfileLockPrompt.setNewLockPin(authenticationAction: authenticationAction)
                hasLockPin = true
                lockPinIsLegacy = StarkfinLegacyPin.isLockPinLegacy
                UIDevice.feedback(.success)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                lockError = error
            }
        }
    }

    /// Turns PIN to leave off for every profile, with a notice naming them.
    private func removeLockPin() {
        Task { @MainActor in
            do {
                try await StarkfinHouseholdGate.confirm(
                    .removeLockPin,
                    reason: ProfileLockRules.removeLockPinPrompt,
                    authenticationAction: authenticationAction
                )

                StarkfinProfileLockStore.removeLockPin()
                StarkfinProfileLockStore.pinRemoved(.lockPin)
                hasLockPin = false
                lockPinIsLegacy = StarkfinLegacyPin.isLockPinLegacy
                UIDevice.feedback(.success)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                lockError = error
            }
        }
    }

    /// "Full · PIN", "Restricted". A household profile's PIN is the one on the server (final review M9).
    private static func status(of user: UserState) -> String {
        let type = user.starkfinIsNewProfile ? "Not chosen yet" : (user.starkfinProfileType?.title ?? ProfileType.default.title)
        return user.starkfinShowsPin ? "\(type) · PIN" : type
    }
}
