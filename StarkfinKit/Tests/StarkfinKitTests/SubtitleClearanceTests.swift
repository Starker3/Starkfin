//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SubtitleClearanceTests {

    // MARK: clearance

    @Test
    func `no controls on screen leaves no clearance`() {
        #expect(SubtitleClearance.bottomClearance(areaMaxY: 1080, controlsTopY: nil, gap: 30) == 0)
    }

    @Test
    func `clearance reaches from the area bottom to the controls top plus the gap`() {
        // Apple TV: controls start 230 pt above the bottom of a 1080 pt screen.
        #expect(SubtitleClearance.bottomClearance(areaMaxY: 1080, controlsTopY: 850, gap: 30) == 260)
    }

    @Test
    func `controls below the subtitle area need no clearance`() {
        // iPhone portrait: the player ends above the controls.
        #expect(SubtitleClearance.bottomClearance(areaMaxY: 300, controlsTopY: 400, gap: 12) == 0)
    }

    @Test
    func `clearance is measured from the area's own bottom, not the screen's`() {
        // Area 100...700; controls start at 650.
        #expect(SubtitleClearance.bottomClearance(areaMaxY: 700, controlsTopY: 650, gap: 10) == 60)
    }

    // MARK: resting margin

    @Test
    func `resting margin is 8 percent of the height with a 24 pt floor`() {
        #expect(SubtitleClearance.restingMargin(areaHeight: 1080) == 86.4)
        #expect(SubtitleClearance.restingMargin(areaHeight: 200) == 24)
    }

    // MARK: bottom limit

    @Test
    func `without controls subtitles rest at the usual margin`() {
        #expect(SubtitleClearance.bottomLimit(areaMinY: 0, areaMaxY: 1080, clearance: 0) == 1080 - 86.4)
    }

    @Test
    func `controls taller than the resting margin lift the subtitles above them`() {
        #expect(SubtitleClearance.bottomLimit(areaMinY: 0, areaMaxY: 1080, clearance: 260) == 820)
    }

    @Test
    func `controls lower than the resting margin leave the subtitles where they are`() {
        #expect(SubtitleClearance.bottomLimit(areaMinY: 0, areaMaxY: 1080, clearance: 40) == 1080 - 86.4)
    }

    @Test
    func `the limit never goes above the top of the area`() {
        #expect(SubtitleClearance.bottomLimit(areaMinY: 100, areaMaxY: 700, clearance: 900) == 100)
    }

    // MARK: positioned cues

    @Test
    func `a positioned cue reaching under the limit moves up to end at it`() {
        #expect(SubtitleClearance.lift(cueMaxY: 1000, limit: 820) == 180)
    }

    @Test
    func `a positioned cue above the limit stays put`() {
        #expect(SubtitleClearance.lift(cueMaxY: 400, limit: 820) == 0)
    }
}
