//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PlayerTitleFormatterTests {

    @Test
    func `episodes show the series and an episode line`() {
        let title = PlayerTitleFormatter.title(
            kind: .episode,
            name: "The Long Night",
            seriesName: "Game of Thrones",
            seasonNumber: 8,
            episodeNumber: 3
        )
        #expect(title == PlayerTitle(title: "Game of Thrones", subtitle: "S8:E3 · The Long Night"))
    }

    @Test
    func `episode line drops missing parts`() {
        let noNumbers = PlayerTitleFormatter.title(
            kind: .episode, name: "Pilot", seriesName: "Lost", seasonNumber: nil, episodeNumber: nil
        )
        #expect(noNumbers == PlayerTitle(title: "Lost", subtitle: "Pilot"))

        let noName = PlayerTitleFormatter.title(
            kind: .episode, name: "  ", seriesName: "Lost", seasonNumber: 1, episodeNumber: 2
        )
        #expect(noName == PlayerTitle(title: "Lost", subtitle: "S1:E2"))
    }

    @Test
    func `episode without a series name leads with its own title`() {
        let title = PlayerTitleFormatter.title(
            kind: .episode, name: "Pilot", seriesName: nil, seasonNumber: 1, episodeNumber: 1
        )
        #expect(title == PlayerTitle(title: "Pilot", subtitle: "S1:E1"))
    }

    @Test
    func `movies show the name only`() {
        let title = PlayerTitleFormatter.title(
            kind: .movie, name: "Inception", seriesName: nil, seasonNumber: nil, episodeNumber: nil
        )
        #expect(title == PlayerTitle(title: "Inception", subtitle: nil))
    }

    @Test
    func `movies add their year as the secondary part`() {
        let title = PlayerTitleFormatter.title(
            kind: .movie, name: "Inception", seriesName: nil, seasonNumber: nil, episodeNumber: nil, year: 2010
        )
        #expect(title == PlayerTitle(title: "Inception", subtitle: "2010"))
    }

    @Test
    func `a year needs a name and only movies show it`() {
        let unnamed = PlayerTitleFormatter.title(
            kind: .movie, name: " ", seriesName: nil, seasonNumber: nil, episodeNumber: nil, year: 2010
        )
        #expect(unnamed == PlayerTitle(title: "", subtitle: nil))

        let notPositive = PlayerTitleFormatter.title(
            kind: .movie, name: "Inception", seriesName: nil, seasonNumber: nil, episodeNumber: nil, year: 0
        )
        #expect(notPositive == PlayerTitle(title: "Inception", subtitle: nil))

        let other = PlayerTitleFormatter.title(
            kind: .other, name: "Home Video", seriesName: nil, seasonNumber: nil, episodeNumber: nil, year: 2019
        )
        #expect(other == PlayerTitle(title: "Home Video", subtitle: nil))

        let episode = PlayerTitleFormatter.title(
            kind: .episode, name: "Pilot", seriesName: "Lost", seasonNumber: 1, episodeNumber: 1, year: 2004
        )
        #expect(episode == PlayerTitle(title: "Lost", subtitle: "S1:E1 · Pilot"))
    }
}
