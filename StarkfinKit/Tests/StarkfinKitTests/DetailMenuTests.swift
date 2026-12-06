//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct DetailMenuTests {

    @Test
    func `movie with one version`() {
        let entries = DetailMenu.entries(
            kind: .movie,
            versionCount: 1,
            hasMediaSource: true,
            hasSeason: false,
            hasSeries: false,
            canPlayFromBeginning: false,
            canShuffle: false,
            isFullProfile: true
        )
        #expect(entries == [.mediaInfo])
    }

    @Test
    func `movie with several versions`() {
        let entries = DetailMenu.entries(
            kind: .movie,
            versionCount: 2,
            hasMediaSource: true,
            hasSeason: false,
            hasSeries: false,
            canPlayFromBeginning: false,
            canShuffle: false,
            isFullProfile: true
        )
        #expect(entries == [.versions, .mediaInfo])
    }

    @Test
    func `series offer the selected season but no media info`() {
        let entries = DetailMenu.entries(
            kind: .series,
            versionCount: 1,
            hasMediaSource: true,
            hasSeason: true,
            hasSeries: false,
            canPlayFromBeginning: false,
            canShuffle: false,
            isFullProfile: true
        )
        #expect(entries == [.markSeasonWatched])
    }

    @Test
    func `episodes offer everything`() {
        let entries = DetailMenu.entries(
            kind: .episode,
            versionCount: 3,
            hasMediaSource: true,
            hasSeason: true,
            hasSeries: true,
            canPlayFromBeginning: false,
            canShuffle: false,
            isFullProfile: true
        )
        #expect(entries == [.versions, .mediaInfo, .markSeasonWatched, .goToSeries])
    }

    @Test
    func `movies never get season or series entries`() {
        let entries = DetailMenu.entries(
            kind: .movie,
            versionCount: 1,
            hasMediaSource: false,
            hasSeason: true,
            hasSeries: true,
            canPlayFromBeginning: false,
            canShuffle: false,
            isFullProfile: true
        )
        #expect(entries.isEmpty)
    }

    // MARK: - The long-press menu's options (NER-981)

    @Test
    func `a page that resumes offers play from beginning first`() {
        let entries = DetailMenu.entries(
            kind: .movie, versionCount: 2, hasMediaSource: true, hasSeason: false, hasSeries: false,
            canPlayFromBeginning: true, canShuffle: false, isFullProfile: true
        )
        #expect(entries == [.playFromBeginning, .versions, .mediaInfo])
    }

    @Test
    func `a series offers play from beginning, then shuffle, then the season`() {
        let entries = DetailMenu.entries(
            kind: .series, versionCount: 1, hasMediaSource: true, hasSeason: true, hasSeries: false,
            canPlayFromBeginning: true, canShuffle: true, isFullProfile: true
        )
        #expect(entries == [.playFromBeginning, .shuffle, .markSeasonWatched])
    }

    @Test
    func `shuffle alone keeps the menu`() {
        // A collection or folder: nothing else to offer, but shuffle.
        let entries = DetailMenu.entries(
            kind: .other, versionCount: 0, hasMediaSource: false, hasSeason: false, hasSeries: false,
            canPlayFromBeginning: false, canShuffle: true, isFullProfile: false
        )
        #expect(entries == [.shuffle])
    }

    @Test
    func `the order is play from beginning, shuffle, then the existing entries`() {
        let entries = DetailMenu.entries(
            kind: .episode, versionCount: 2, hasMediaSource: true, hasSeason: true, hasSeries: true,
            canPlayFromBeginning: true, canShuffle: true, isFullProfile: true
        )
        #expect(entries == [.playFromBeginning, .shuffle, .versions, .mediaInfo, .markSeasonWatched, .goToSeries])
    }

    @Test
    func `media info is for Full profiles only, as in the long-press menu`() {
        let restricted = DetailMenu.entries(
            kind: .episode, versionCount: 2, hasMediaSource: true, hasSeason: true, hasSeries: true,
            canPlayFromBeginning: true, canShuffle: false, isFullProfile: false
        )
        #expect(restricted == [.playFromBeginning, .versions, .markSeasonWatched, .goToSeries])

        // A Restricted profile on a movie with one version and nothing to resume: no menu.
        let empty = DetailMenu.entries(
            kind: .movie, versionCount: 1, hasMediaSource: true, hasSeason: false, hasSeries: false,
            canPlayFromBeginning: false, canShuffle: false, isFullProfile: false
        )
        #expect(empty.isEmpty)
    }

    @Test
    func `season toggle titles`() {
        #expect(DetailMenu.seasonToggleTitle(seasonName: "Season 2", isPlayed: false) == "Mark Season 2 Watched")
        #expect(DetailMenu.seasonToggleTitle(seasonName: "Specials", isPlayed: true) == "Mark Specials Unwatched")
        #expect(DetailMenu.seasonToggleTitle(seasonName: nil, isPlayed: false) == "Mark Season Watched")
        #expect(DetailMenu.seasonToggleTitle(seasonName: "  ", isPlayed: true) == "Mark Season Unwatched")
    }
}
