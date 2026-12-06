//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PlayLinkNoticeTests {

    @Test
    func `a 404 says the item isn't available for the profile`() {
        #expect(PlayLinkNotice.unavailable(statusCode: 404, profileName: "Kids") == "This isn't available for Kids.")
    }

    @Test
    func `any other failure keeps the item page fallback`() {
        #expect(PlayLinkNotice.unavailable(statusCode: nil, profileName: "Kids") == nil)
        #expect(PlayLinkNotice.unavailable(statusCode: 401, profileName: "Kids") == nil)
        #expect(PlayLinkNotice.unavailable(statusCode: 500, profileName: "Kids") == nil)
    }
}
