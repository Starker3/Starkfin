//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Who sees Swiftfin's extras in the iOS app (iOS foundation spec 3, owner D5). Chromecast stays for everyone.
public enum ExtrasRules {

    /// The admin dashboard (with the server logs) and the item editor: only a Full profile on this device whose
    /// Jellyfin account is an administrator. Never a Restricted profile, one that hasn't chosen its type, or a
    /// household profile.
    public static func showsAdminExtras(
        type: ProfileType?,
        isNewProfile: Bool,
        isHouseholdProfile: Bool,
        isAdministrator: Bool
    ) -> Bool {
        type == .full && !isNewProfile && !isHouseholdProfile && isAdministrator
    }

    /// Deleting an item from its page: only a Full profile on this device (any Jellyfin account with server
    /// delete rights; controller ruling D5a). Never a Restricted profile, one that hasn't chosen its type, or a
    /// household profile.
    public static func showsDelete(type: ProfileType?, isNewProfile: Bool, isHouseholdProfile: Bool) -> Bool {
        type == .full && !isNewProfile && !isHouseholdProfile
    }

    /// Quick Connect approval and Change password: hidden for household profiles, which Homestead refuses both
    /// for (F5).
    public static func showsAccountExtras(isHouseholdProfile: Bool) -> Bool {
        !isHouseholdProfile
    }
}
