//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit
import Testing

struct DetailComebackRulesTests {

    @Test
    func `a page on screen rebuilds after a long time away (NER-1039)`() {
        // The owner's case: a show's page left open while the TV played several episodes.
        #expect(DetailComebackRules.refresh(awaySeconds: 45 * 60, hasContent: true, isShown: true) == .rebuildNow)
    }

    @Test
    func `a page under another page or tab rebuilds when it's shown again`() {
        #expect(DetailComebackRules.refresh(awaySeconds: 600, hasContent: true, isShown: false) == .rebuildOnAppear)
    }

    @Test
    func `the minimum time away is enough`() {
        let minimum = DetailComebackRules.minimumAwaySeconds

        #expect(DetailComebackRules.refresh(awaySeconds: minimum, hasContent: true, isShown: true) == .rebuildNow)
    }

    @Test
    func `a quick trip to another app changes nothing`() {
        // The app was still running and its socket connected, so the page heard any change.
        let justUnder = DetailComebackRules.minimumAwaySeconds - 0.1

        #expect(DetailComebackRules.refresh(awaySeconds: 0, hasContent: true, isShown: true) == .none)
        #expect(DetailComebackRules.refresh(awaySeconds: justUnder, hasContent: true, isShown: true) == .none)
        #expect(DetailComebackRules.refresh(awaySeconds: justUnder, hasContent: true, isShown: false) == .none)
    }

    @Test
    func `the minimum is a few seconds`() {
        #expect(DetailComebackRules.minimumAwaySeconds == 5)
    }

    @Test
    func `no time in the background changes nothing`() {
        // No background was seen while this page existed.
        #expect(DetailComebackRules.refresh(awaySeconds: nil, hasContent: true, isShown: true) == .none)
        #expect(DetailComebackRules.refresh(awaySeconds: nil, hasContent: true, isShown: false) == .none)
    }

    @Test
    func `a page without content is left alone`() {
        // Still loading (that load is fresh), or showing an error with its own Try again.
        #expect(DetailComebackRules.refresh(awaySeconds: 600, hasContent: false, isShown: true) == .none)
        #expect(DetailComebackRules.refresh(awaySeconds: 600, hasContent: false, isShown: false) == .none)
    }

    @Test
    func `a clock moved back while away counts as a long time away`() {
        // The time away is unknown, so the page can't know it heard everything.
        #expect(DetailComebackRules.refresh(awaySeconds: -120, hasContent: true, isShown: true) == .rebuildNow)
        #expect(DetailComebackRules.refresh(awaySeconds: -120, hasContent: true, isShown: false) == .rebuildOnAppear)
    }
}
