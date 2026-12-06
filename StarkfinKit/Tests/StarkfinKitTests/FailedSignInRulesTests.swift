//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct FailedSignInRulesTests {

    @Test
    func `a failed switch keeps naming the profile that stays open (NER-1022)`() {
        // Picking B fails because B's stored record has gone; A stays open. The stored "signed in" profile must say
        // A again, or a real expired sign-in on A is ignored and A's settings are read from the signed-out suite.
        #expect(FailedSignInRules.signedInUserID(afterFailureWithOpenProfile: "A") == "A")
    }

    @Test
    func `a failed sign-in with nothing open is signed out, as upstream`() {
        #expect(FailedSignInRules.signedInUserID(afterFailureWithOpenProfile: nil) == nil)
    }
}
