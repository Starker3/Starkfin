//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct HeroPicksTests {

    private func title(_ id: String, series: String? = nil) -> HeroPickCandidate {
        HeroPickCandidate(id: id, seriesID: series)
    }

    @Test
    func `continue watching comes first, in its order`() {
        let ids = HeroPicks.pick(resume: [title("r1"), title("r2")], latestByLibrary: [[title("m1")]])
        #expect(ids == ["r1", "r2", "m1"])
    }

    @Test
    func `libraries take turns with their newest additions`() {
        let ids = HeroPicks.pick(
            resume: [],
            latestByLibrary: [[title("m1"), title("m2")], [title("t1"), title("t2"), title("t3")]]
        )
        #expect(ids == ["m1", "t1", "m2", "t2", "t3"])
    }

    @Test
    func `no title shows twice`() {
        let ids = HeroPicks.pick(resume: [title("m1")], latestByLibrary: [[title("m1"), title("m2")]])
        #expect(ids == ["m1", "m2"])
    }

    @Test
    func `an episode and its show are one title`() {
        let ids = HeroPicks.pick(resume: [title("e5", series: "bluey")], latestByLibrary: [[title("bluey"), title("m1")]])
        #expect(ids == ["e5", "m1"])
    }

    @Test
    func `two episodes of one show are one title`() {
        let ids = HeroPicks.pick(
            resume: [title("e1", series: "s"), title("e2", series: "s"), title("m1")],
            latestByLibrary: []
        )
        #expect(ids == ["e1", "m1"])
    }

    @Test
    func `at most six titles by default`() {
        let resume = (1 ... 4).map { title("r\($0)") }
        let latest = [(1 ... 4).map { title("m\($0)") }]

        #expect(HeroPicks.limit == 6)
        #expect(HeroPicks.pick(resume: resume, latestByLibrary: latest) == ["r1", "r2", "r3", "r4", "m1", "m2"])
    }

    @Test
    func `a smaller limit is kept`() {
        #expect(HeroPicks.pick(resume: [title("r1"), title("r2")], latestByLibrary: [[title("m1")]], limit: 1) == ["r1"])
        #expect(HeroPicks.pick(resume: [title("r1")], latestByLibrary: [], limit: 0).isEmpty)
    }

    @Test
    func `nothing to show gives no titles`() {
        #expect(HeroPicks.pick(resume: [], latestByLibrary: []).isEmpty)
        #expect(HeroPicks.pick(resume: [], latestByLibrary: [[], []]).isEmpty)
    }
}
