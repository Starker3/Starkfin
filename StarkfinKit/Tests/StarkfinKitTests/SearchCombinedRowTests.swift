//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SearchCombinedRowTests {

    @Test
    func `a movie and a show share a row`() {
        #expect(SearchCombinedRow.combines(movies: 1, series: 1))
    }

    @Test
    func `up to three titles share a row`() {
        #expect(SearchCombinedRow.combines(movies: 2, series: 1))
        #expect(SearchCombinedRow.combines(movies: 1, series: 2))
    }

    @Test
    func `more than three titles keep their own rows`() {
        #expect(!SearchCombinedRow.combines(movies: 2, series: 2))
        #expect(!SearchCombinedRow.combines(movies: 3, series: 1))
    }

    @Test
    func `one type alone keeps its own row`() {
        #expect(!SearchCombinedRow.combines(movies: 2, series: 0))
        #expect(!SearchCombinedRow.combines(movies: 0, series: 3))
        #expect(!SearchCombinedRow.combines(movies: 0, series: 0))
    }

    @Test
    func `badges name movies and shows`() {
        #expect(SearchCombinedRow.badge(forItemType: "Movie") == "Movie")
        #expect(SearchCombinedRow.badge(forItemType: "Series") == "TV show")
    }

    @Test
    func `other types get no badge`() {
        #expect(SearchCombinedRow.badge(forItemType: "Person") == nil)
        #expect(SearchCombinedRow.badge(forItemType: nil) == nil)
    }

    @Test
    func `badges name episodes`() {
        #expect(SearchCombinedRow.badge(forItemType: "Episode") == "Episode")
    }

    @Test
    func `two of three types share a row, episodes included`() {
        #expect(SearchCombinedRow.combines(movies: 1, series: 0, episodes: 1))
        #expect(SearchCombinedRow.combines(movies: 0, series: 1, episodes: 1))
        #expect(SearchCombinedRow.combines(movies: 1, series: 1, episodes: 0))
        #expect(SearchCombinedRow.combines(movies: 1, series: 1, episodes: 1))
        #expect(SearchCombinedRow.combines(movies: 2, series: 0, episodes: 1))
    }

    @Test
    func `three-type rule: one type alone or more than three keep their rows`() {
        #expect(!SearchCombinedRow.combines(movies: 2, series: 0, episodes: 0))
        #expect(!SearchCombinedRow.combines(movies: 0, series: 0, episodes: 3))
        #expect(!SearchCombinedRow.combines(movies: 0, series: 0, episodes: 0))
        #expect(!SearchCombinedRow.combines(movies: 2, series: 0, episodes: 2))
        #expect(!SearchCombinedRow.combines(movies: 1, series: 1, episodes: 2))
    }
}
