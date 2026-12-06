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

struct HomeRowRefreshRulesTests {

    private let watched = RowUserData(
        isPlayed: false,
        playbackPositionTicks: 1_200_000_000,
        playCount: 1,
        lastPlayedDate: Date(timeIntervalSince1970: 1_800_000_000),
        isFavorite: false,
        likes: nil
    )

    // MARK: - Which user-data changes count (NER-795)

    @Test
    func `the same row data from two endpoints is no change`() {
        // `/Items/{id}` and the list endpoints differ in Key, PlayedPercentage rounding, UnplayedItemCount and the
        // like; those aren't in RowUserData, so they never count.
        #expect(!HomeRowRefreshRules.changesRows(watched, watched))
    }

    @Test
    func `each field that can move a row counts`() {
        var played = watched
        played.isPlayed = true
        var position = watched
        position.playbackPositionTicks = 1_300_000_000
        var count = watched
        count.playCount = 2
        var last = watched
        last.lastPlayedDate = Date(timeIntervalSince1970: 1_800_000_100)
        var favourite = watched
        favourite.isFavorite = true
        var likes = watched
        likes.likes = true

        for changed in [played, position, count, last, favourite, likes] {
            #expect(HomeRowRefreshRules.changesRows(watched, changed))
        }
    }

    @Test
    func `user data appearing or going counts`() {
        #expect(HomeRowRefreshRules.changesRows(nil, watched))
        #expect(HomeRowRefreshRules.changesRows(watched, nil))
        #expect(!HomeRowRefreshRules.changesRows(nil, nil))
    }

    // MARK: - Spacing a row's store-change refreshes

    @Test
    func `a change just after a row loaded waits 5 s from that load`() {
        // Sign-in: the row loads, then the hero's fetch reports a change a second later.
        #expect(HomeRowRefreshRules.storeRefreshDelay(secondsSinceLastLoad: 1) == 4)
    }

    @Test
    func `a change long after the last load refreshes almost at once`() {
        #expect(HomeRowRefreshRules.storeRefreshDelay(secondsSinceLastLoad: 60) == HomeRowRefreshRules.coalescingDelay)
        #expect(HomeRowRefreshRules.storeRefreshDelay(secondsSinceLastLoad: nil) == HomeRowRefreshRules.coalescingDelay)
    }

    @Test
    func `a clock moved back counts as a fresh load`() {
        #expect(HomeRowRefreshRules.storeRefreshDelay(secondsSinceLastLoad: -30) == HomeRowRefreshRules.minimumSpacing)
    }

    // MARK: - The debug line

    @Test
    func `the debug line names the trigger and the row, never an id`() {
        let line = HomeRowRefreshRules.debugLine(trigger: .userDataChanged, row: "Next Up")

        #expect(line == "Row refresh: Next Up, after a user-data change")
        #expect(HomeRowRefreshRules
            .debugLine(trigger: .libraryChanged, row: "Recently Added") == "Row refresh: Recently Added, after a library change")
        #expect(HomeRowRefreshRules
            .debugLine(trigger: .itemDeleted, row: "Favorites") == "Row refresh: Favorites, after an item was deleted")
    }
}
