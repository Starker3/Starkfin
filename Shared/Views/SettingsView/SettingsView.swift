//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import StarkfinKit
import SwiftUI

struct SettingsView: View {

    #if os(iOS)
    @Default(.userAppearance)
    private var appearance
    #endif

    @Default(.userAccentColor)
    private var accentColor

    @InjectedObject(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    // MARK: - Body

    var body: some View {
        Form(image: .formLogo) {
            serverSection
            #if os(tvOS)
            // Starkfin: the profile's own settings (PIN, subtitles & audio, avatar) sit directly in Settings.
            StarkfinProfileSettingsSections(showsPinLimit: true)
            #elseif os(iOS)
            // Starkfin for iOS: the profile's own settings sit directly in Settings, as on tvOS (iOS foundation spec 3).
            StarkfinProfileSettingsSections(showsPinLimit: true)
            #endif
            customizeSection
            #if os(tvOS)
            StarkfinProfilesSettingsSection()
            StarkfinTopShelfSettingsSection()
            // Starkfin: the screensaver page (NER-933).
            StarkfinScreensaverSettingsSection()
            #elseif os(iOS)
            // Starkfin for iOS: Settings > Profiles, as on tvOS, then Open straight into (iOS foundation spec 2, 3).
            StarkfinProfilesSettingsSection()
            StarkfinOpenStraightIntoSection()
            #endif
            diagnosticsSection
        }
        #if os(iOS)
        .navigationTitle(L10n.settings)
            .navigationBarCloseButton {
                router.dismiss()
            }
        #endif
    }

    // MARK: - Server Section

    @ViewBuilder
    private var serverSection: some View {
        if let userSession = userSessionManager.currentSession {
            Section {
                #if !os(tvOS)
                // Starkfin: no user row on tvOS. Its page only had the PIN, which is in Settings itself.
                // Starkfin for iOS: the profile's own name, not a household profile's internal account name, and no
                // way to its page when nothing there applies to it (final fix round B7, B8).
                // Starkfin for iOS: the profile's chosen avatar, as on its Who's Watching tile (NER-992).
                let opensUserPage = StarkfinExtras.userRowOpensPage(for: userSession.user)
                StarkfinOpenProfileRow(
                    user: userSession.user,
                    server: userSession.server,
                    name: StarkfinExtras.userRowData(for: userSession.user).name ?? L10n.unknown,
                    action: opensUserPage ? {
                        router.route(to: .localUserSettings(user: userSession.user.data))
                    } : nil
                )
                .allowsHitTesting(opensUserPage)
                .accessibilityRemoveTraits(opensUserPage ? [] : .isButton)
                #endif

                ChevronButton(
                    L10n.server,
                    action: {
                        router.route(to: .editLocalServer(server: userSession.server))
                    }
                ) {
                    Label {
                        Text(userSession.server.name)
                    } icon: {
                        if !userSession.server.isVersionCompatible {
                            Image(systemName: "exclamationmark.circle.fill")
                        }
                    }
                    .labelStyle(.sectionFooterWithImage(imageStyle: .orange))
                }

                #if os(iOS)
                // Starkfin for iOS: a Full administrator only, never a Restricted or household profile (spec D5).
                if StarkfinExtras.showsAdminExtras(for: userSession.user) {
                    ChevronButton(L10n.dashboard) {
                        router.route(to: .adminDashboard)
                    }
                }
                #endif
            }
        }

        Section {
            Button {
                Task { @MainActor in
                    UIDevice.impact(.medium)
                    await userSessionManager.signOut(reason: .explicit)
                    router.dismiss()
                }
            } label: {
                Text(L10n.switchUser)
                    .frame(maxWidth: .infinity)
                    // Otherwise non-Liquid Glass only uses text height
                    .if(!UIDevice.supportsLiquidGlass) { button in
                        button
                            .frame(maxHeight: .infinity)
                    }
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(accentColor)
            #if os(iOS)
            .controlSize(.large)
            #endif
        }

        #if os(tvOS)
        // Starkfin: Sign out, so the only profile or the last Full profile can leave this TV (owner TV test 16 Nov).
        // A plain red row under Switch user (fix round 1, M5).
        if StarkfinSignOut.isAvailable(for: userSessionManager.currentSession?.user) {
            Section {
                StarkfinSignOutButton()
            }
        }
        #elseif os(iOS)
        // Starkfin for iOS: Sign out under Switch user, as on tvOS (owner TV test 16 Nov).
        if StarkfinSignOut.isAvailable(for: userSessionManager.currentSession?.user) {
            Section {
                StarkfinSignOutButton()
            }
        }
        #endif
    }

    // MARK: - Customization Section

    private var customizeSection: some View {
        Section {
            #if os(iOS)
            // Starkfin for iOS: no Appearance picker; the app is always dark, as on the Apple TV (part 2 spec W7).
            #endif

            #if os(iOS)
            // Starkfin for iOS: the accent colour is each profile's own, beside its avatar, as on tvOS (it moved to
            // `StarkfinProfileSettingsSections`, iOS foundation plan Task 8).
            #endif

            ChevronButton(L10n.advanced) {
                router.route(to: .customizeSettingsView)
            }
        } header: {
            Text(L10n.customize)
        } footer: {
            Text(L10n.viewsMayRequireRestart)
        }
    }

    // MARK: - Diagnostics Section

    private var diagnosticsSection: some View {
        Section {

            if ExperimentalSettingsView.isEnabled {
                ChevronButton(L10n.experimental) {
                    router.route(to: .experimentalSettings)
                }
            }

            ChevronButton(L10n.logs) {
                router.route(to: .log)
            }

            #if os(tvOS)
            ChevronButton("Open-source licences") {
                router.route(to: .starkfinLicences)
            }

            // The Apple TV has no browser: a page with the policy's text and a QR code (NER-1077).
            ChevronButton("Privacy policy") {
                router.route(to: .starkfinPrivacyPolicy)
            }
            #elseif os(iOS)
            // Starkfin for iOS: as on tvOS (iOS foundation spec 3).
            ChevronButton("Open-source licences") {
                router.route(to: .starkfinLicences)
            }

            // Apple's required in-app link to the privacy policy (NER-1077).
            ChevronButton("Privacy policy", external: true) {
                UIApplication.shared.open(StarkfinPrivacyPolicy.url)
            }

            // Starkfin for iOS: the app's version, as Restricted profiles see it too (App Store readiness C2).
            StarkfinAppVersionRow()
            #endif

            #if DEBUG
            ChevronButton("Debug") {
                router.route(to: .debugSettings)
            }
            #endif
        }
    }
}
