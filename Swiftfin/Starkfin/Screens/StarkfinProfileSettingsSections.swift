//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileSettings.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import JellyfinAPI
import StarkfinKit
import SwiftUI

/// The signed-in profile's own settings on iOS, as on the Apple TV (`Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileSettings.swift`):
/// - its PIN, set here by a Full profile only (a Restricted profile's shows On or Off; a household profile's is set
///   from its main account);
/// - for a Full profile, the wrong-PIN limit, which covers every profile on this device;
/// - its Jellyfin subtitle and audio preferences,
/// - its avatar and accent colour.
///
/// Shown directly in a Full profile's Settings and as the whole of a Restricted profile's
/// (`StarkfinRestrictedSettingsView`). Subtitles on skip back stays an Apple TV
/// setting (plan ruling R14).
struct StarkfinProfileSettingsSections: View {

    @Default(.starkfinLimitWrongPins)
    private var limitWrongPins

    /// This profile's own accent colour (NER-847, plan ruling R5).
    @Default(.userAccentColor)
    private var accentColor

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Router
    private var router

    @State
    private var pinLimitError: Error?
    /// This profile's own PIN here is a leftover that isn't 4 digits (NER-1041). Read as the section appears, so it
    /// follows a change on the Security page.
    @State
    private var ownPinIsLegacy = false

    /// The PIN row follows the own PIN page's changes.
    @StoredValue
    private var accessPolicy: LocalUserAccessPolicy
    @StoredValue
    private var builtInAvatarID: String

    /// Upstream's Video Player settings use it the same way, for the same preferences.
    @StateObject
    private var viewModel: ServerUserAdminViewModel

    /// The configuration with this page's edits. The view model's copy changes only once a save succeeds, and a
    /// refresh that finishes late replaces it, so edits build on this one (review N5).
    @State
    private var editedConfiguration: UserConfiguration?

    /// The device-wide wrong-PIN limit, with the PIN (NER-806). Full profiles only.
    private let showsPinLimit: Bool
    /// Only a Full profile sets its own PIN; a Restricted one's is set on its page in Settings > Profiles.
    private let canSetOwnPin: Bool
    /// A household profile's main account, which sets its PIN on the server. `nil` for every other profile.
    private let householdMainName: String?
    /// A household main: its PIN is the household PIN (owner, 15 Nov).
    private let isHouseholdMain: Bool
    private let householdPinIsOn: Bool

    init(showsPinLimit: Bool = false) {
        self.showsPinLimit = showsPinLimit

        let userSession = Container.shared.currentUserSession()
        self.canSetOwnPin = userSession.map { session in
            ProfileTypeRules.canSetOwnPin(ProfileSummary(
                id: session.user.id,
                type: session.user.starkfinProfileType,
                isNew: session.user.starkfinIsNewProfile
            ))
        } ?? false
        self.householdMainName = userSession.flatMap { session in
            session.user.starkfinIsHouseholdProfile ? (session.user.starkfinHouseholdMain?.username ?? "the main account") : nil
        }
        self.isHouseholdMain = userSession?.user.starkfinIsHouseholdMain ?? false
        self.householdPinIsOn = userSession.map { $0.user.starkfinIsHouseholdMain && $0.user.starkfinHasOwnPin } ?? false
        _accessPolicy = StoredValue(.User.accessPolicy(id: userSession?.user.id ?? ""))
        _builtInAvatarID = StoredValue(.User.starkfinAvatar(id: userSession?.user.id ?? ""))
        _viewModel = StateObject(wrappedValue: ServerUserAdminViewModel(user: userSession?.user.data ?? UserDto()))
    }

    var body: some View {
        // A household profile's PIN is set from its main account: only the limit is left.
        if householdMainName == nil || showsPinLimit {
            pinSection
        }

        languageSection
            .onFirstAppear {
                viewModel.refresh()
            }
            .errorMessage($viewModel.error)

        avatarSection
    }

    // MARK: - PIN

    private var limitFooter: String {
        "With the limit on, after 5 wrong PINs in a row any profile on this \(StarkfinDevice.name) waits before trying again: 30 seconds, then 2 minutes, then 10 minutes."
    }

    private var pinSection: some View {
        Section {
            if householdMainName == nil {
                let title = isHouseholdMain ? HouseholdCopy.householdPinTitle : "PIN"
                let isOn = isHouseholdMain ? householdPinIsOn : accessPolicy == .requirePin

                // A leftover PIN that isn't 4 digits says so until it's changed (NER-1041).
                let value = LegacyPinRules.rowValue(isOn: isOn, isLegacy: !isHouseholdMain && ownPinIsLegacy)

                if canSetOwnPin {
                    ChevronButton(title, content: value) {
                        router.route(to: .starkfinOwnPin)
                    }
                } else {
                    LabeledContent(title, value: value)
                }
            }

            if showsPinLimit {
                // Through `setOn`, so every profile's wrong-PIN count is cleared when it changes.
                Toggle("Limit wrong PIN attempts", isOn: Binding(
                    get: { limitWrongPins },
                    set: { setPinLimit($0) }
                ))
                .errorMessage($pinLimitError)
            }
        } header: {
            Text("PIN")
        } footer: {
            VStack(alignment: .leading) {
                if householdMainName == nil, !isHouseholdMain, ownPinIsLegacy {
                    Text(LegacyPinRules.rowWarning(.own(canChange: canSetOwnPin)))
                }

                if isHouseholdMain {
                    Text(verbatim: StarkfinDevice
                        .wording(showsPinLimit ? "\(HouseholdCopy.householdPinExplanation) \(limitFooter)" : HouseholdCopy
                            .householdPinExplanation))
                } else if let householdMainName {
                    Text("\(HouseholdCopy.ownPinSetByMain(main: householdMainName)) \(limitFooter)")
                } else if showsPinLimit {
                    Text("Asked for when this profile is chosen in Who's Watching. \(limitFooter)")
                } else if canSetOwnPin {
                    Text("Asked for when this profile is chosen in Who's Watching.")
                } else {
                    Text("Asked for when this profile is chosen in Who's Watching. \(ProfileTypeRules.pinSetByFullProfileNote)")
                }
            }
        }
        .onAppear {
            ownPinIsLegacy = Container.shared.currentUserSession().map { StarkfinLegacyPin.isLegacy($0.user) } ?? false
        }
    }

    /// Turning the limit on needs nothing. Turning it off ends every wait and lifts the limit, so it asks for this
    /// profile's own PIN first, counted while the limit is still on (NER-797 security review).
    private func setPinLimit(_ isOn: Bool) {
        guard !isOn else {
            StarkfinPinLimit.setOn(true)
            return
        }

        Task { @MainActor in
            do {
                guard let user = Container.shared.currentUserSession()?.user else {
                    throw ErrorMessage(L10n.unknownError)
                }

                try await StarkfinHouseholdGate.confirm(
                    .wrongPinLimitOff,
                    by: user,
                    reason: "Enter your PIN to stop limiting wrong PINs",
                    authenticationAction: authenticationAction
                )

                StarkfinPinLimit.setOn(false)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                pinLimitError = error
            }
        }
    }

    // MARK: - Subtitles & audio

    /// Saves to the user's Jellyfin configuration, so other Jellyfin apps follow it.
    private func updateConfiguration(_ modify: (inout UserConfiguration) -> Void) {
        guard viewModel.user.id != nil, var configuration = self.configuration else { return }

        modify(&configuration)
        editedConfiguration = configuration
        viewModel.updateConfiguration(configuration)
    }

    private var configuration: UserConfiguration? {
        editedConfiguration ?? viewModel.user.configuration
    }

    private var languageSection: some View {
        Section {
            StarkfinLanguagePicker("Audio language", threeLetterISOLanguageName: Binding(
                get: { configuration?.audioLanguagePreference },
                set: { newValue in
                    updateConfiguration { $0.audioLanguagePreference = newValue }
                }
            ))

            Picker(L10n.subtitleMode, selection: Binding(
                get: { configuration?.subtitleMode ?? .default },
                set: { newValue in
                    updateConfiguration { $0.subtitleMode = newValue }
                    // Starkfin for iOS: a mode chosen here beats this device's caption setting, on every device of
                    // this account (track selection spec, rule 3).
                    markSubtitleModeSet()
                }
            )) {
                ForEach(SubtitlePlaybackMode.allCases, id: \.self) { mode in
                    Text(mode.displayTitle)
                        .tag(mode)
                }
            }

            StarkfinLanguagePicker("Subtitle language", threeLetterISOLanguageName: Binding(
                get: { configuration?.subtitleLanguagePreference },
                set: { newValue in
                    updateConfiguration { $0.subtitleLanguagePreference = newValue }
                }
            ))
        } header: {
            Text("Subtitles & audio")
        } footer: {
            VStack(alignment: .leading) {
                Text("Saved to your Jellyfin account, so your other Jellyfin apps use them too.")
                Text(L10n.starkfinSubtitleModeCaptionNote(StarkfinDevice.name))
            }
        }
    }

    /// Sets the "subtitle mode set in Starkfin" marker for this profile's Jellyfin user (`StarkfinSubtitleAccount`).
    private func markSubtitleModeSet() {
        guard let userSession = Container.shared.currentUserSession() else { return }

        Task {
            await StarkfinSubtitleAccount.markModeSetInStarkfin(userSession)
        }
    }

    // MARK: - Avatar

    private var avatarSection: some View {
        Section {
            Picker("Avatar", selection: $builtInAvatarID) {
                Text("Use my profile picture")
                    .tag("")

                ForEach(BuiltInAvatar.all) { avatar in
                    StarkfinBuiltInAvatarLabel(avatar: avatar)
                        .tag(avatar.id)
                }
            }
            // Also the account's picture on the server, unless someone else set one (NER-1080).
            .onChange(of: builtInAvatarID) { _, avatarID in
                StarkfinServerAvatar.setJellyfinPicture(avatarID: avatarID, userSession: Container.shared.currentUserSession())
            }

            ColorPicker(L10n.accentColor, selection: $accentColor, supportsOpacity: false)
        } header: {
            Text("Avatar and colour")
        } footer: {
            // A household profile's server picture is Homestead's, set from its page (NER-1080).
            if Container.shared.currentUserSession()?.user.starkfinIsHouseholdProfile ?? false {
                Text("Both are this profile's own, on this \(StarkfinDevice.name) only.")
            } else {
                Text(
                    "The colour is this profile's own, on this \(StarkfinDevice.name) only. A built-in avatar also becomes your profile picture on the server, unless you have a picture there that Starkfin didn't set."
                )
            }
        }
    }
}

/// A Restricted profile's Settings on iOS, as on the Apple TV: Switch user (iOS has no sidebar profile button, plan
/// ruling R12) in a Full profile's look and place (NER-979), Sign out while no profile on this device is Full, then
/// only its own settings and Open straight into (iOS foundation spec 2: whatever the profile's type).
struct StarkfinRestrictedSettingsView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Injected(\.currentUserSession)
    private var userSession

    @InjectedObject(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    @State
    private var error: Error?

    var body: some View {
        Form {
            // Switch user as a Full profile's Settings shows it, and where (NER-979): Swiftfin's filled button above
            // the profile's own settings, with Sign out under it.
            StarkfinSwitchUserSection {
                switchUser()
            }

            // Recovery (owner TV test 16 Nov): while no profile on this device is Full, a Restricted profile can
            // sign out too.
            if StarkfinSignOut.isAvailable(for: userSession?.user) {
                Section {
                    StarkfinSignOutButton()
                }
            }

            StarkfinProfileSettingsSections()
            StarkfinOpenStraightIntoSection()

            // Open-source licences and the app's version, as a Full profile's Settings shows them (App Store
            // readiness C2, C11).
            Section {
                ChevronButton("Open-source licences") {
                    router.route(to: .starkfinLicences)
                }

                // Apple's required in-app link to the privacy policy (NER-1077).
                ChevronButton("Privacy policy", external: true) {
                    UIApplication.shared.open(StarkfinPrivacyPolicy.url)
                }

                StarkfinAppVersionRow()
            }
        }
        .navigationTitle(L10n.settings)
        // Inline, as a Full profile's Settings (owner fix round 2).
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarCloseButton {
            router.dismiss()
        }
        .errorMessage($error)
    }

    /// While this profile is locked, leaving needs a parent's PIN or the Lock PIN first, as the Apple TV's profile
    /// tab asks (NER-935, plan ruling R12). Unlocking ends the lock; a per-profile lock starts again at its next pick.
    private func switchUser() {
        Task { @MainActor in
            do {
                if StarkfinProfileLockStore.activeLock() != nil {
                    try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)
                    StarkfinProfileLockStore.end()
                }

                UIDevice.impact(.medium)
                await userSessionManager.signOut(reason: .explicit)
                router.dismiss()
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }
}
