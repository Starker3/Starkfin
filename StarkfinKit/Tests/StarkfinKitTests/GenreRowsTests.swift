//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct GenreRowsTests {

    @Test
    func `top three by count`() {
        let genres = [
            GenreCount(name: "Drama", itemCount: 10),
            GenreCount(name: "Action", itemCount: 30),
            GenreCount(name: "Comedy", itemCount: 20),
            GenreCount(name: "Horror", itemCount: 5),
        ]
        #expect(GenreRows.top(genres) == ["Action", "Comedy", "Drama"])
    }

    @Test
    func `ties break by name`() {
        let genres = [
            GenreCount(name: "Western", itemCount: 5),
            GenreCount(name: "Action", itemCount: 5),
            GenreCount(name: "crime", itemCount: 5),
            GenreCount(name: "Drama", itemCount: 5),
        ]
        #expect(GenreRows.top(genres) == ["Action", "crime", "Drama"])
    }

    @Test
    func `skips empty genres`() {
        let genres = [GenreCount(name: "Action", itemCount: 0), GenreCount(name: "Drama", itemCount: 2)]
        #expect(GenreRows.top(genres) == ["Drama"])
    }

    @Test
    func `skips blank names`() {
        let genres = [GenreCount(name: "  ", itemCount: 50), GenreCount(name: "Drama", itemCount: 1)]
        #expect(GenreRows.top(genres) == ["Drama"])
    }

    @Test
    func `returns fewer when fewer exist`() {
        #expect(GenreRows.top([GenreCount(name: "Drama", itemCount: 1)]) == ["Drama"])
        #expect(GenreRows.top([]) == [])
        #expect(GenreRows.maximumRows == 3)
    }
}
