//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PinDotsTests {

    // MARK: - Slots

    @Test
    func `every prompt starts with 4 empty slots`() {
        // Final fix round B2: a prompt for an existing PIN starts with 4 empty slots, as a new PIN's does.
        #expect(PinDots(digitCount: 0, isNewPin: true).slots == 4)
        #expect(PinDots(digitCount: 0, isNewPin: false).slots == 4)
    }

    @Test
    func `digits past 4 add a dot each`() {
        #expect(PinDots(digitCount: 3, isNewPin: false).slots == 4)
        #expect(PinDots(digitCount: 4, isNewPin: false).slots == 4)
        #expect(PinDots(digitCount: 5, isNewPin: false).slots == 5)
        #expect(PinDots(digitCount: 9, isNewPin: false).slots == 9)
    }

    @Test
    func `the slots never depend on anything but the digits typed`() {
        // Nothing is derived from a stored PIN's length: there's no input for it.
        for count in 0 ... 12 {
            #expect(PinDots(digitCount: count, isNewPin: false).slots == max(4, count))
        }
    }

    // MARK: - VoiceOver

    @Test
    func `a new PIN's label gives the total`() {
        #expect(PinDots(digitCount: 0, isNewPin: true).accessibilityLabel == "PIN, 0 of 4 digits")
        #expect(PinDots(digitCount: 3, isNewPin: true).accessibilityLabel == "PIN, 3 of 4 digits")
    }

    @Test
    func `an existing PIN's label gives no total`() {
        #expect(PinDots(digitCount: 0, isNewPin: false).accessibilityLabel == "PIN, no digits entered")
        #expect(PinDots(digitCount: 1, isNewPin: false).accessibilityLabel == "PIN, 1 digit entered")
        #expect(PinDots(digitCount: 2, isNewPin: false).accessibilityLabel == "PIN, 2 digits entered")
        #expect(PinDots(digitCount: 6, isNewPin: false).accessibilityLabel == "PIN, 6 digits entered")
    }
}
