//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SessionExpiryRulesTests {

    private typealias R = SessionExpiryRules

    @Test
    func `a 401 on the signed-in profile's client signs it out`() {
        #expect(R.signsOut(clientUserID: "mia", currentUserID: "mia", signedInUserID: "mia"))
    }

    @Test
    func `a late 401 from a previous profile's client is ignored`() {
        #expect(!R.signsOut(clientUserID: "dad", currentUserID: "mia", signedInUserID: "mia"))
    }

    @Test
    func `a 401 while switching away from its profile is ignored`() {
        // Dad is still current while the switch to Mia runs: signing out would sign Mia out once she's current.
        #expect(!R.signsOut(clientUserID: "dad", currentUserID: "dad", signedInUserID: "mia"))
    }

    @Test
    func `a 401 while signing out, or with nobody signed in, is ignored`() {
        #expect(!R.signsOut(clientUserID: "dad", currentUserID: "dad", signedInUserID: nil))
        #expect(!R.signsOut(clientUserID: "dad", currentUserID: nil, signedInUserID: nil))
    }
}
