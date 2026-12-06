//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct SignInAgainRulesTests {

    // MARK: - Which check (owner, 26 Nov; NER-1014)

    @Test
    func `a household main signing in again with its password isn't asked for a PIN`() {
        #expect(SignInAgainRules.pinCheck(isHouseholdMain: true, withPassword: true) == .none)
    }

    @Test
    func `a household main signing in again through Quick Connect gives its household PIN, checked on the server`() {
        #expect(SignInAgainRules.pinCheck(isHouseholdMain: true, withPassword: false) == .householdServer)
    }

    @Test
    func `any other account is asked for its PIN on this device, as before`() {
        #expect(SignInAgainRules.pinCheck(isHouseholdMain: false, withPassword: true) == .thisDevice)
        #expect(SignInAgainRules.pinCheck(isHouseholdMain: false, withPassword: false) == .thisDevice)
    }

    // MARK: - What the household check accepts

    @Test
    func `Homestead's match is accepted`() {
        #expect(SignInAgainRules.accepts(.server("1357"), followsServer: true))
    }

    @Test
    func `only the device's old copy isn't enough while the account's PIN is on the server`() {
        // The server didn't answer: the copy here may be from before the PIN changed elsewhere.
        #expect(!SignInAgainRules.accepts(.thisTV("1357"), followsServer: true))
    }

    @Test
    func `an account whose PIN no longer follows the server is checked here, as everywhere`() {
        #expect(SignInAgainRules.accepts(.thisTV("1357"), followsServer: false))
    }

    @Test
    func `nothing to ask is accepted`() {
        #expect(SignInAgainRules.accepts(.notAsked, followsServer: false))
    }

    // MARK: - The device's copy afterwards

    @Test
    func `the out-of-date mark is cleared only after this device's own check`() {
        #expect(SignInAgainRules.clearsOutdatedPinMark(after: .thisDevice))
        #expect(!SignInAgainRules.clearsOutdatedPinMark(after: .none))
        #expect(!SignInAgainRules.clearsOutdatedPinMark(after: .householdServer))
    }
}
