//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct ItemDetailRoutingTests {

    @Test
    func `movies series and episodes use starkfin`() {
        for type in ["Movie", "Series", "Episode"] {
            #expect(ItemDetailRouting.destination(itemType: type, itemID: "i", seriesID: "s") == .starkfin)
        }
    }

    @Test
    func `seasons open their series with the season selected`() {
        #expect(
            ItemDetailRouting.destination(itemType: "Season", itemID: "season-2", seriesID: "show")
                == .seriesSeason(seriesID: "show", seasonID: "season-2")
        )
    }

    @Test
    func `seasons without A series keep upstream`() {
        #expect(ItemDetailRouting.destination(itemType: "Season", itemID: "season-2", seriesID: nil) == .upstream)
        #expect(ItemDetailRouting.destination(itemType: "Season", itemID: "season-2", seriesID: "") == .upstream)
    }

    @Test
    func `everything else keeps upstream`() {
        for type in ["BoxSet", "Person", "Folder", "CollectionFolder", "Video", "MusicVideo", "TvChannel"] {
            #expect(ItemDetailRouting.destination(itemType: type, itemID: "i", seriesID: nil) == .upstream)
        }
        #expect(ItemDetailRouting.destination(itemType: nil, itemID: "i", seriesID: nil) == .upstream)
    }

    @Test
    func `items without an ID keep upstream`() {
        #expect(ItemDetailRouting.destination(itemType: "Movie", itemID: nil, seriesID: nil) == .upstream)
        #expect(ItemDetailRouting.destination(itemType: "Movie", itemID: "", seriesID: nil) == .upstream)
    }
}
