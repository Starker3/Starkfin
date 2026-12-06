//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SidebarLayoutTests {

    @Test
    func `without Seerr`() {
        let sections = SidebarLayout.sections(isRequestsAvailable: false)
        #expect(sections == [.profile, .home, .search, .libraries, .settings])
    }

    @Test
    func `with Seerr, Requests sits before Settings`() {
        let sections = SidebarLayout.sections(isRequestsAvailable: true)
        #expect(sections == [.profile, .home, .search, .libraries, .requests, .settings])
    }

    @Test
    func `missing policy counts as non-admin`() {
        #expect(SidebarLayout.isAdministrator(true))
        #expect(!SidebarLayout.isAdministrator(false))
        #expect(!SidebarLayout.isAdministrator(nil))
    }
}
