//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct HeroSelectionTests {

    @Test
    func `resume item wins`() {
        let id = HeroSelection.defaultItemID(firstResumeID: "resume", firstLatestIDs: ["latest-a", "latest-b"])
        #expect(id == "resume")
    }

    @Test
    func `first non empty latest row when nothing to resume`() {
        let id = HeroSelection.defaultItemID(firstResumeID: nil, firstLatestIDs: [nil, "latest-b", "latest-c"])
        #expect(id == "latest-b")
    }

    @Test
    func `nil when everything is empty`() {
        #expect(HeroSelection.defaultItemID(firstResumeID: nil, firstLatestIDs: []) == nil)
        #expect(HeroSelection.defaultItemID(firstResumeID: nil, firstLatestIDs: [nil, nil]) == nil)
    }

    @Test
    func `first row is the first one with items`() {
        let rows: [(id: String, hasItems: Bool)] = [("continue", false), ("next-up", true), ("latest", true)]
        #expect(HeroSelection.firstRowID(rows) == "next-up")
        #expect(HeroSelection.firstRowID([("continue", true), ("next-up", true)]) == "continue")
        #expect(HeroSelection.firstRowID([("continue", false)]) == nil)
        #expect(HeroSelection.firstRowID([]) == nil)
    }

    @Test
    func `focus debounce is 250 milliseconds`() {
        #expect(HeroSelection.focusDebounce == .milliseconds(250))
    }

    @Test
    func `hero is shorter above a poster row`() {
        // 1080 pt screen: hero + 60 pt gap + a focused portrait row (about 540 pt) must fit.
        #expect(HeroSelection.heightFraction(firstRowIsPortrait: true) == 0.38)
        #expect(1080 * HeroSelection.heightFraction(firstRowIsPortrait: true) + 60 + 540 <= 1080 - 60)
        #expect(HeroSelection.heightFraction(firstRowIsPortrait: false) == 0.55)
    }

    @Test
    func `first row focus margin keeps Home at the top`() {
        // Measured on Home (1020 pt viewport): the focus engine asks for 96 pt with a landscape
        // first row; a portrait one (shorter hero) works out to about 72 pt.
        #expect(HeroSelection.restingOffset(proposed: 96, viewportHeight: 1020) == 0)
        #expect(HeroSelection.restingOffset(proposed: 72, viewportHeight: 1020) == 0)
        #expect(HeroSelection.restingOffset(proposed: 0, viewportHeight: 1020) == 0)
    }

    @Test
    func `second row still scrolls`() {
        // Measured: 536 pt (landscape second row), 685 pt (portrait second row).
        #expect(HeroSelection.restingOffset(proposed: 536, viewportHeight: 1020) == 536)
        #expect(HeroSelection.restingOffset(proposed: 685, viewportHeight: 1020) == 685)
        #expect(HeroSelection.restingOffset(proposed: 200, viewportHeight: 1020) == 200)
    }
}
