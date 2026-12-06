//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// One kind of sidebar entry, in display order (spec 5.1). `libraries` expands to one tab per library.
public enum SidebarSection: Equatable, Sendable {

    case profile
    case home
    case search
    case libraries
    case requests
    case settings
}

/// Which sidebar entries a profile sees (spec 5.1, 5.6; profile types spec).
public enum SidebarLayout {

    /// Jellyfin's `Policy.IsAdministrator`. A missing policy counts as non-admin.
    public static func isAdministrator(_ isAdministratorFlag: Bool?) -> Bool {
        isAdministratorFlag == true
    }

    /// Requests only while Seerr is available (M5 supplies it). Every profile has Settings; a Restricted
    /// profile's holds only My profile (`ProfileType.hasAppSettings`).
    public static func sections(isRequestsAvailable: Bool) -> [SidebarSection] {
        var sections: [SidebarSection] = [.profile, .home, .search, .libraries]

        if isRequestsAvailable {
            sections.append(.requests)
        }
        sections.append(.settings)

        return sections
    }
}
