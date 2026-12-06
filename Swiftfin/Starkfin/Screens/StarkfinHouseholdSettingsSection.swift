//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdSettingsSection.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import StarkfinKit
import SwiftUI

/// Settings > Profiles > Household profiles on iOS, as on the Apple TV (started from its view of the same name) (spec 6). It lists the
/// household's profiles and offers Add profile.
/// It shows only while signed in as a main account that isn't a Jellyfin administrator, with Homestead there
/// (D15, as the controller ruled): never for an administrator or a household profile, and nothing at all
/// without Homestead (owner rule 1). Homestead lets only the main account's own sign-in manage (Q2).
struct StarkfinHouseholdSettingsSection: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Injected(\.currentUserSession)
    private var userSession

    @Router
    private var router

    /// The signed-in account's household as last seen. Observed, so a refresh anywhere redraws the section.
    @StoredValue
    private var household: StarkfinStoredHousehold

    /// Bumped by a profile's page, so the types and PINs shown here follow its changes.
    @State
    private var revision = 0

    @State
    private var error: Error?

    init() {
        _household = StoredValue(.User.starkfinHousehold(id: Container.shared.currentUserSession()?.user.id ?? ""))
    }

    /// The signed-in main account when it may manage its household here (D15 override).
    private var main: UserState? {
        guard let main = userSession?.user,
              !main.starkfinIsHouseholdProfile,
              main.data.policy?.isAdministrator != true,
              household.record?.canManage == true
        else { return nil }

        return main
    }

    var body: some View {
        // Read so a change on a profile's page redraws the rows.
        let _ = revision

        if let main, let record = household.record {
            let types = StarkfinHouseholdLock.types([main.id: record])

            Section {
                ForEach(record.profiles) { member in
                    ChevronButton(member.name, content: Self.status(of: member, types: types)) {
                        router.route(to: .starkfinManageHouseholdProfile(mainID: main.id, profileID: member.id) {
                            revision += 1
                        })
                    }
                }

                Button(HouseholdCopy.addProfile) {
                    addProfile(main: main)
                }
                // On one row, as Settings > Profiles does: on a Section they'd go on every row.
                .errorMessage($error)
                .task {
                    // The latest list. Only reached with Homestead there, so it adds no call without it.
                    await StarkfinHouseholdStore.refresh(accountID: main.id)
                }
            } header: {
                Text(HouseholdCopy.sectionTitle)
            } footer: {
                Text(HouseholdCopy.sectionFooter(main: main.username))
            }
        }
    }

    /// The main account's PIN first, then the form (spec 6: `masterPin` on create).
    private func addProfile(main: UserState) {
        Task { @MainActor in
            do {
                let masterPin = try await StarkfinHouseholdManager.masterPin(
                    of: main,
                    reason: HouseholdCopy.mainPinToAdd(main: main.username),
                    authenticationAction: authenticationAction
                )
                router.route(to: .starkfinHouseholdNewProfile(mainID: main.id, masterPin: masterPin, opensAfterCreate: false))
            } catch {
                guard !starkfinIsCancellation(error) else { return }

                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    /// "Full · PIN", "Restricted". The type is stored on this TV by the profile's id; the PIN is Homestead's.
    private static func status(of member: HouseholdMember, types: [String: ProfileType]) -> String {
        let type = types[HouseholdRules.normalizedID(member.id)] ?? .restricted
        return member.hasPin ? "\(type.title) · PIN" : type.title
    }
}
