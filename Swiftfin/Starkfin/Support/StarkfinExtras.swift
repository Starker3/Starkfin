//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import Foundation
import JellyfinAPI
import StarkfinKit

/// The app side of `ExtrasRules` (iOS foundation spec 3, owner D5).
enum StarkfinExtras {

    static func showsAdminExtras(for user: UserState?) -> Bool {
        guard let user else { return false }

        return ExtrasRules.showsAdminExtras(
            type: user.starkfinProfileType,
            isNewProfile: user.starkfinIsNewProfile,
            isHouseholdProfile: user.starkfinIsHouseholdProfile,
            isAdministrator: user.data.policy?.isAdministrator == true
        )
    }

    /// For code that doesn't hold the user, such as the item page's buttons.
    static var showsAdminExtrasForCurrentUser: Bool {
        showsAdminExtras(for: Container.shared.currentUserSession()?.user)
    }

    /// Item deletion (controller ruling D5a): a Full profile only. The page's buttons don't hold the user.
    static var showsDeleteForCurrentUser: Bool {
        guard let user = Container.shared.currentUserSession()?.user else { return false }

        return ExtrasRules.showsDelete(
            type: user.starkfinProfileType,
            isNewProfile: user.starkfinIsNewProfile,
            isHouseholdProfile: user.starkfinIsHouseholdProfile
        )
    }

    /// The item page's buttons: the item editor's (refresh metadata, subtitles, edit metadata) and Delete.
    static func allows(_ button: ItemActionButton) -> Bool {
        switch button {
        case .refresh, .subtitles, .editMetadata:
            showsAdminExtrasForCurrentUser
        case .delete:
            showsDeleteForCurrentUser
        default:
            true
        }
    }

    static func showsAccountExtras(for user: UserState?) -> Bool {
        ExtrasRules.showsAccountExtras(isHouseholdProfile: user?.starkfinIsHouseholdProfile ?? false)
    }

    /// Settings' user row opens the user page only when something on it applies: today that's Quick Connect and
    /// Password, which a household profile doesn't have (final fix round B8).
    static func userRowOpensPage(for user: UserState) -> Bool {
        showsAccountExtras(for: user)
    }

    /// Settings' user row shows the profile's name. A household profile's Jellyfin account has an internal name
    /// (`<main>_<name>`), so it shows the name Homestead gives it, as Who's Watching does (final fix round B7).
    static func userRowData(for user: UserState) -> UserDto {
        var data = user.data
        if user.starkfinIsHouseholdProfile,
           let tile = StarkfinHouseholdStore.tile(forProfileID: user.id, serverID: user.serverID)
        {
            data.name = tile.name
        }
        return data
    }
}
