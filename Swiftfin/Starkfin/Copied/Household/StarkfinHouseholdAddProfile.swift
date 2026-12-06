//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdAddProfile.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Foundation
import StarkfinKit

/// Who's Watching's Add profile (spec 4a): with a household main account on this TV and Homestead there, it
/// asks whether to add a profile to a household or sign in to another account.
enum StarkfinHouseholdAddProfile {

    /// Each account on `serverID` that Homestead has been asked about. An administrator's record has no `main`,
    /// so it is never offered (ruling D15); nor is an account that isn't Full on this TV (owner, 16 Nov).
    static func inputs(serverID: String) -> [HouseholdAddInput] {
        StarkfinHouseholdStore.accounts(serverID: serverID).compactMap { account in
            guard let record = StarkfinHouseholdStore.record(for: account.id) else { return nil }

            return HouseholdAddInput(
                mainID: account.id,
                mainName: account.username,
                record: record,
                mainHasLocalPin: account.starkfinHasPin,
                mainType: account.starkfinIsNewProfile ? nil : account.starkfinProfileType
            )
        }
    }
}
