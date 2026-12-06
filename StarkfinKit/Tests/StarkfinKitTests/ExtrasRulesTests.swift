//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct ExtrasRulesTests {

    private typealias R = ExtrasRules

    @Test
    func `a Full administrator sees the admin extras`() {
        #expect(R.showsAdminExtras(type: .full, isNewProfile: false, isHouseholdProfile: false, isAdministrator: true))
    }

    @Test
    func `a Full profile that isn't an administrator doesn't`() {
        #expect(!R.showsAdminExtras(type: .full, isNewProfile: false, isHouseholdProfile: false, isAdministrator: false))
    }

    @Test
    func `a Restricted administrator doesn't`() {
        #expect(!R.showsAdminExtras(type: .restricted, isNewProfile: false, isHouseholdProfile: false, isAdministrator: true))
    }

    @Test
    func `a profile that hasn't chosen its type doesn't`() {
        #expect(!R.showsAdminExtras(type: nil, isNewProfile: false, isHouseholdProfile: false, isAdministrator: true))
        #expect(!R.showsAdminExtras(type: .full, isNewProfile: true, isHouseholdProfile: false, isAdministrator: true))
    }

    @Test
    func `a household profile never does`() {
        #expect(!R.showsAdminExtras(type: .full, isNewProfile: false, isHouseholdProfile: true, isAdministrator: true))
    }

    @Test
    func `delete shows for a Full profile only`() {
        #expect(R.showsDelete(type: .full, isNewProfile: false, isHouseholdProfile: false))
        #expect(!R.showsDelete(type: .restricted, isNewProfile: false, isHouseholdProfile: false))
        #expect(!R.showsDelete(type: nil, isNewProfile: false, isHouseholdProfile: false))
        #expect(!R.showsDelete(type: .full, isNewProfile: true, isHouseholdProfile: false))
        #expect(!R.showsDelete(type: .full, isNewProfile: false, isHouseholdProfile: true))
    }

    @Test
    func `Quick Connect and Change password are hidden for household profiles only`() {
        #expect(!R.showsAccountExtras(isHouseholdProfile: true))
        #expect(R.showsAccountExtras(isHouseholdProfile: false))
    }
}
