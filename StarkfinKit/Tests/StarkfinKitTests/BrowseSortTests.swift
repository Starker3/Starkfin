//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct BrowseSortTests {

    @Test
    func `menu order and titles`() {
        #expect(BrowseSort.allCases == [.name, .dateAdded, .releaseDate, .rating, .random])
        #expect(BrowseSort.allCases.map(\.title) == ["Name", "Date Added", "Release Date", "Rating", "Random"])
    }

    @Test
    func `server sort keys`() {
        #expect(BrowseSort.allCases.map(\.rawValue) == ["SortName", "DateCreated", "PremiereDate", "CommunityRating", "Random"])
    }

    @Test
    func `default directions`() {
        #expect(!BrowseSort.name.defaultDescending)
        #expect(BrowseSort.dateAdded.defaultDescending)
        #expect(BrowseSort.releaseDate.defaultDescending)
        #expect(BrowseSort.rating.defaultDescending)
        #expect(!BrowseSort.random.defaultDescending)
        #expect(BrowseSort.name.supportsDirection)
        #expect(!BrowseSort.random.supportsDirection)
    }

    @Test
    func `reads current sort key`() {
        #expect(BrowseSort(sortKey: "SortName") == .name)
        #expect(BrowseSort(sortKey: "Name") == .name)
        #expect(BrowseSort(sortKey: "DateCreated") == .dateAdded)
        #expect(BrowseSort(sortKey: "Random") == .random)
        #expect(BrowseSort(sortKey: "PlayCount") == nil)
        #expect(BrowseSort(sortKey: nil) == nil)
    }
}

struct FilterBarTextTests {

    @Test
    func `genre label`() {
        #expect(FilterBarText.genres([]) == "Genres")
        #expect(FilterBarText.genres(["Action"]) == "Action")
        #expect(FilterBarText.genres(["Action", "Comedy", "Drama"]) == "Action +2")
    }

    @Test
    func `sort label`() {
        #expect(FilterBarText.sort(.name, descending: false) == "Name ↑")
        #expect(FilterBarText.sort(.dateAdded, descending: true) == "Date Added ↓")
        #expect(FilterBarText.sort(.random, descending: true) == "Random")
    }
}
