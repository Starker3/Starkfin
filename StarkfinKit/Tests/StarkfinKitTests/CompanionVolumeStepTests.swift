//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// The remote's − and + beside the volume slider (NER-1033): each moves the TV's volume one step, 1 %, within 0–100.
struct CompanionVolumeStepTests {

    @Test
    func `a step is one percent`() {
        #expect(CompanionVolumeStep.step == 1)
        #expect(CompanionVolumeStep.level(from: 40, direction: .up) == 41)
        #expect(CompanionVolumeStep.level(from: 40, direction: .down) == 39)
    }

    @Test
    func `the ends are as far as it goes`() {
        #expect(CompanionVolumeStep.level(from: 100, direction: .up) == nil)
        #expect(CompanionVolumeStep.level(from: 0, direction: .down) == nil)
        #expect(CompanionVolumeStep.level(from: 99, direction: .up) == 100)
        #expect(CompanionVolumeStep.level(from: 1, direction: .down) == 0)
    }

    @Test
    func `a level outside 0–100 is clamped first`() {
        #expect(CompanionVolumeStep.level(from: 140, direction: .up) == nil)
        #expect(CompanionVolumeStep.level(from: 140, direction: .down) == 99)
        #expect(CompanionVolumeStep.level(from: -5, direction: .down) == nil)
        #expect(CompanionVolumeStep.level(from: -5, direction: .up) == 1)
    }

    @Test
    func `a TV that hasn't said its level reads as 0, as the slider shows it`() {
        #expect(CompanionVolumeStep.level(from: nil, direction: .up) == 1)
        #expect(CompanionVolumeStep.level(from: nil, direction: .down) == nil)
    }

    @Test
    func `the buttons' words`() {
        #expect(CompanionCopy.volumeDown == "Volume down")
        #expect(CompanionCopy.volumeUp == "Volume up")
    }
}
