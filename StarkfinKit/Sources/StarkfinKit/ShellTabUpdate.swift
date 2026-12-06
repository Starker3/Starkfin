//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// When the sidebar may take a new tab list in place: libraries that load after sign-in (Wi-Fi
/// rejoining after wake) and Seerr found on a later activation. Tabs whose id stays keep their
/// navigation state, so adding tabs is safe; `StarkfinTabView` holds any other update back until
/// this says yes, instead of rebuilding the shell and losing every stack and the open player.
public enum ShellTabUpdate {

    /// `true` when nothing is presented above the tabs (a player, a sheet, a Settings page) and no
    /// tab that would go is selected or has pages pushed.
    public static func canApply(
        currentTabIDs: [String],
        newTabIDs: [String],
        selectedTabID: String?,
        pushedTabIDs: Set<String>,
        isPresenting: Bool
    ) -> Bool {
        guard !isPresenting else { return false }

        let removed = Set(currentTabIDs).subtracting(newTabIDs)

        if let selectedTabID, removed.contains(selectedTabID) {
            return false
        }

        return removed.isDisjoint(with: pushedTabIDs)
    }
}
