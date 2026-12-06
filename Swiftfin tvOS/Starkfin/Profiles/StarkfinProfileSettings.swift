//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

/// The signed-in profile's own settings (profile types spec, "My profile"): its PIN (set here by a Full profile
/// only; a Restricted profile's shows On or Off, owner, 13 Nov evening), its Jellyfin subtitle
/// and audio preferences, subtitles on skip back and its avatar. Sections, shown directly in a Full
/// profile's Settings and as the whole of a Restricted profile's (`StarkfinRestrictedSettingsView`).
struct StarkfinProfileSettingsSections: View {

    @Default(.starkfinLimitWrongPins)
    private var limitWrongPins

    /// This profile's own accent colour (NER-847).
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

    /// The PIN row follows Security's changes.
    @StoredValue
    private var accessPolicy: LocalUserAccessPolicy
    @StoredValue
    private var builtInAvatarID: String
    @StoredValue
    private var subtitlesOnSkipBack: Bool

    /// Upstream's Video Player settings use it the same way, for the same preferences.
    @StateObject
    private var viewModel: ServerUserAdminViewModel

    /// The configuration with this page's edits. The view model's copy changes only once a save
    /// succeeds, and a refresh that finishes late replaces it, so edits build on this one instead: a
    /// quick second edit keeps the first, and a late refresh can't undo one (review N5).
    @State
    private var editedConfiguration: UserConfiguration?

    /// The device-wide wrong-PIN limit, with the PIN (NER-806). Full profiles only.
    private let showsPinLimit: Bool

    /// Only a Full profile sets its own PIN; a Restricted one's is set on its page in Settings > Profiles.
    private let canSetOwnPin: Bool

    /// A household profile's main account, which sets its PIN on the server: no PIN row here (final review I1).
    /// `nil` for every other profile.
    private let householdMainName: String?

    /// A household main: its PIN is the household PIN (owner, 15 Nov). Every other account is as before.
    private let isHouseholdMain: Bool
    /// Read once, not on every render (fix round 1, M7).
    private let householdPinIsOn: Bool

    init(showsPinLimit: Bool = false) {
        self.showsPinLimit = showsPinLimit

        let userSession = Container.shared.currentUserSession()
        // Type only: a summary would also read the keychain, on every init.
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
        _subtitlesOnSkipBack = StoredValue(.User.starkfinSubtitlesOnSkipBack(id: userSession?.user.id ?? ""))
        _viewModel = StateObject(wrappedValue: ServerUserAdminViewModel(user: userSession?.user.data ?? UserDto()))
    }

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

    var body: some View {
        // A household profile's PIN is set from its main account (final review I1): only the limit is left.
        if householdMainName == nil || showsPinLimit {
            pinSection
        }
        // On the section that shows the Jellyfin preferences, so a Full profile's longer Settings loads
        // them once that section is reached.
        languageSection
            .onFirstAppear {
                viewModel.refresh()
            }
            .errorMessage($viewModel.error)
        skipBackSection
        avatarSection
    }

    // MARK: - PIN

    /// Upstream's Security page, with Starkfin's 4-digit PINs confirmed twice. For a Full profile,
    /// also the wrong-PIN limit, which covers every profile on this TV. A Restricted profile only sees
    /// whether it has one.
    private var pinSection: some View {
        Section {
            // A household profile has no PIN row: its PIN is on the server, set from its main account's Settings.
            if householdMainName == nil {
                // A household main's row is its household PIN, set here or on the server (owner, 15 Nov).
                let title = isHouseholdMain ? HouseholdCopy.householdPinTitle : "PIN"
                let isOn = isHouseholdMain ? householdPinIsOn : accessPolicy == .requirePin

                // A leftover PIN that isn't 4 digits says so until it's changed (NER-1041).
                let value = LegacyPinRules.rowValue(isOn: isOn, isLegacy: !isHouseholdMain && ownPinIsLegacy)

                if canSetOwnPin {
                    ChevronButton(title, content: value) {
                        router.route(to: .localUserSecurity)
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
                    // The switch to open with it is on the Security page (owner, 15 Nov).
                    Text(
                        showsPinLimit
                            ? "\(HouseholdCopy.householdPinExplanation) With the limit on, after 5 wrong PINs in a row any profile on this Apple TV waits before trying again: 30 seconds, then 2 minutes, then 10 minutes."
                            : HouseholdCopy.householdPinExplanation
                    )
                } else if let householdMainName {
                    Text(
                        "\(HouseholdCopy.ownPinSetByMain(main: householdMainName)) With the limit on, after 5 wrong PINs in a row any profile on this Apple TV waits before trying again: 30 seconds, then 2 minutes, then 10 minutes."
                    )
                } else if showsPinLimit {
                    Text(
                        "Asked for when this profile is chosen in Who's Watching. With the limit on, after 5 wrong PINs in a row any profile on this Apple TV waits before trying again: 30 seconds, then 2 minutes, then 10 minutes."
                    )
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

    /// Turning the limit on needs nothing. Turning it off ends every wait and lifts the limit, so it asks
    /// for this profile's own PIN first, counted while the limit is still on (NER-797 security review).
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

    private var languageSection: some View {
        Section {
            StarkfinLanguagePicker("Audio language", threeLetterISOLanguageName: Binding(
                get: { configuration?.audioLanguagePreference },
                set: { newValue in
                    updateConfiguration { $0.audioLanguagePreference = newValue }
                }
            ))

            ListRowMenu(L10n.subtitleMode, selection: Binding(
                get: { configuration?.subtitleMode ?? .default },
                set: { newValue in
                    updateConfiguration { $0.subtitleMode = newValue }
                    // Starkfin: a mode chosen here beats the Apple TV's caption setting, on every device of this
                    // account (track selection spec, rule 3).
                    markSubtitleModeSet()
                }
            ))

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
                Text(L10n.starkfinSubtitleModeCaptionNote("Apple TV"))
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

    // MARK: - Skip back

    private var skipBackSection: some View {
        Section {
            Toggle("Subtitles on skip back", isOn: $subtitlesOnSkipBack)
        } footer: {
            Text("Shows subtitles for a few seconds after you skip back, then hides them again. Saved on this Apple TV.")
        }
    }

    // MARK: - Avatar

    private var avatarSection: some View {
        Section {
            ListRowMenu("Avatar", subtitle: BuiltInAvatar.stored(builtInAvatarID)?.title ?? "Profile picture") {
                Picker("Avatar", selection: $builtInAvatarID) {
                    Text("Use my profile picture")
                        .tag("")

                    ForEach(BuiltInAvatar.all) { avatar in
                        StarkfinBuiltInAvatarLabel(avatar: avatar)
                            .tag(avatar.id)
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .listRowInsets(.zero)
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
                Text("Both are this profile's own, on this Apple TV only.")
            } else {
                Text(
                    "The colour is this profile's own, on this Apple TV only. A built-in avatar also becomes your profile picture on the server, unless you have a picture there that Starkfin didn't set."
                )
            }
        }
    }
}

/// A Restricted profile's Settings: only its own settings, beside its avatar.
struct StarkfinRestrictedSettingsView: View {

    @Injected(\.currentUserSession)
    private var userSession

    @Router
    private var router

    var body: some View {
        Form {
            StarkfinProfileSettingsSections()

            // The privacy policy stays reachable for a Restricted profile (NER-1077).
            Section {
                ChevronButton("Privacy policy") {
                    router.route(to: .starkfinPrivacyPolicy)
                }
            }

            // Recovery (owner TV test 16 Nov): while no profile on this TV is Full, a Restricted profile can sign
            // out too, since there's no Full profile whose control it would bypass. Otherwise it has none.
            if StarkfinSignOut.isAvailable(for: userSession?.user) {
                Section {
                    StarkfinSignOutButton()
                }
            }
        } image: {
            if let userSession {
                VStack(spacing: 32) {
                    StarkfinAvatar(user: userSession.user, server: userSession.server, size: 360)

                    Text(userSession.user.username)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundStyle(StarkfinTheme.text)
                }
            }
        }
    }
}

extension TabItem {

    /// The sidebar's Settings, for every profile type: upstream's Settings (with the profile's own
    /// settings in it) for a Full profile, only the profile's own settings for a Restricted one. Keeps upstream's id, so the tab is still
    /// presented as Settings
    /// (`StarkfinTabView`).
    static func starkfinSettings(profileType: ProfileType) -> TabItem {
        let settings = TabItem.settings

        guard !profileType.hasAppSettings else { return settings }

        return TabItem(id: settings.id, title: settings.displayTitle, systemImage: settings.systemImage) {
            StarkfinRestrictedSettingsView()
        }
    }
}
