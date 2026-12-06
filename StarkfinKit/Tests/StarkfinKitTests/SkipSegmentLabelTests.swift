//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SkipSegmentLabelTests {

    @Test
    func `intro and outro get specific titles`() {
        #expect(SkipSegmentLabel.title(segmentType: "Intro") == "Skip Intro")
        #expect(SkipSegmentLabel.title(segmentType: "Outro") == "Skip Credits")
    }

    @Test
    func `other segments fall back to skip`() {
        #expect(SkipSegmentLabel.title(segmentType: "Recap") == "Skip")
        #expect(SkipSegmentLabel.title(segmentType: "") == "Skip")
    }
}
