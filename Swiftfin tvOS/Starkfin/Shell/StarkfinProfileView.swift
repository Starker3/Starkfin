//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import SwiftUI

/// The sidebar's profile tab (spec 5.1): Who's Watching. Choosing another profile switches to it (with
/// its PIN, if it has one); choosing the signed-in profile goes back to Home. My profile is in Settings.
/// While the profile is locked, the sidebar asks for the unlock PIN before this tab shows (`StarkfinTabView`, NER-935).
struct StarkfinProfileView: View {

    @EnvironmentObject
    private var tabCoordinator: TabCoordinator

    let canDeleteProfiles: Bool
    let currentUserID: String?
    let homeTabID: String

    var body: some View {
        StarkfinWhosWatchingView(
            canDeleteProfiles: canDeleteProfiles,
            currentUserID: currentUserID
        ) {
            selectCurrentUser()
        }
        // A phone's play while this shows asks this profile's tile checks first, then opens it as choosing it again
        // does (NER-1032).
        .onAppear {
            let (currentUserID, homeTabID) = (currentUserID, homeTabID)

            StarkfinWhosWatchingRemote.shared.attach(
                tabCoordinator,
                userSession: Container.shared.userSessionManager().currentSession
            ) { [weak tabCoordinator] in
                Self.selectCurrentUser(currentUserID, homeTabID: homeTabID, tabCoordinator: tabCoordinator)
            }
        }
    }

    private func selectCurrentUser() {
        Self.selectCurrentUser(currentUserID, homeTabID: homeTabID, tabCoordinator: tabCoordinator)
    }

    private static func selectCurrentUser(_ currentUserID: String?, homeTabID: String, tabCoordinator: TabCoordinator?) {
        // Starkfin profile lock: picking this profile again after an unlock locks it again (NER-935).
        StarkfinProfileLockStore.startIfNeeded(signedInUserID: currentUserID)
        tabCoordinator?.selectedTabID = homeTabID
    }
}

extension TabItem {

    static let starkfinProfileID = "starkfin-profile"

    /// - Parameter profileType: only a Full profile may delete other profiles.
    static func starkfinProfile(username: String, currentUserID: String?, profileType: ProfileType, homeTabID: String) -> TabItem {
        TabItem(
            id: starkfinProfileID,
            title: username,
            systemImage: "person.crop.circle"
        ) {
            StarkfinProfileView(canDeleteProfiles: profileType == .full, currentUserID: currentUserID, homeTabID: homeTabID)
        }
    }
}
