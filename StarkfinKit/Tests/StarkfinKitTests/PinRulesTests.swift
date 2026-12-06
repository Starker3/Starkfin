//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PinRulesTests {

    // MARK: - PinLength

    @Test
    func `every new PIN is 4 digits`() {
        // Owner, 15 Nov: there's no length choice any more.
        #expect(PinLength.default == .four)
    }

    @Test
    func `a stored 4- or 6-digit PIN gives its length`() {
        // An older 6-digit PIN keeps working until it's changed.
        #expect(PinLength(storedPin: "1234") == .four)
        #expect(PinLength(storedPin: "000000") == .six)
    }

    @Test
    func `older or missing PINs have no length`() {
        for pin in [nil, "", "123", "12345", "1234567", "12ab", "12345678901234567890"] {
            #expect(PinLength(storedPin: pin) == nil, "\(pin ?? "nil")")
        }
    }

    // MARK: - Typing

    @Test
    func `accepts digits up to the expected length`() {
        #expect(PinRules.accepts("", expectedLength: 4))
        #expect(PinRules.accepts("123", expectedLength: 4))
        #expect(PinRules.accepts("1234", expectedLength: 4))
        #expect(PinRules.accepts("123456", expectedLength: 6))
    }

    @Test
    func `rejects digits past the expected length`() {
        #expect(!PinRules.accepts("12345", expectedLength: 4))
        #expect(!PinRules.accepts("1234567", expectedLength: 6))
    }

    @Test
    func `rejects anything that isn't an ASCII digit`() {
        for text in ["12a", "1 2", "12-3", "١٢٣", "１２"] {
            #expect(!PinRules.accepts(text, expectedLength: 4), "\(text)")
            #expect(!PinRules.accepts(text, expectedLength: nil), "\(text)")
        }
    }

    @Test
    func `no expected length means no cap`() {
        #expect(PinRules.accepts("12345678901234567890", expectedLength: nil))
    }

    @Test
    func `complete only at exactly the expected length`() {
        #expect(PinRules.isComplete("1234", expectedLength: 4))
        #expect(PinRules.isComplete("123456", expectedLength: 6))
        #expect(!PinRules.isComplete("123", expectedLength: 4))
        #expect(!PinRules.isComplete("1234", expectedLength: 6))
        #expect(!PinRules.isComplete("12345", expectedLength: 4))
    }

    @Test
    func `never complete without an expected length`() {
        #expect(!PinRules.isComplete("1234", expectedLength: nil))
        #expect(!PinRules.isComplete("", expectedLength: nil))
    }

    @Test
    func `never complete with non-digits`() {
        #expect(!PinRules.isComplete("12a4", expectedLength: 4))
    }

    // MARK: - Confirming a new PIN

    @Test
    func `confirmation must match exactly`() {
        #expect(PinRules.confirmationMatches("1234", "1234"))
        #expect(!PinRules.confirmationMatches("1234", "1243"))
        #expect(!PinRules.confirmationMatches("1234", "123456"))
        #expect(!PinRules.confirmationMatches("123456", "1234"))
    }

    // MARK: - Prompt text

    @Test
    func `prompt text names the step`() {
        #expect(PinRules.newPinPrompt == "Enter a 4-digit PIN")
        #expect(PinRules.confirmPrompt == "Enter it again to confirm")
        #expect(PinRules.mismatchMessage.hasPrefix("The PINs didn't match"))
    }

    @Test
    func `a new PIN set for another profile names it`() {
        #expect(PinRules.newPinPrompt(for: "Mia") == "Enter a 4-digit PIN for Mia")
        #expect(PinRules.newPinPrompt == "Enter a 4-digit PIN")
    }
}
