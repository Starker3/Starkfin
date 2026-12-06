//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct CardAccessibilityTests {

    @Test
    func `a movie reads its title and kind`() {
        let label = CardAccessibility.label(title: "Up", kind: .movie, detail: nil, playedPercentage: nil, isPlayed: false)
        #expect(label == "Up, Movie")
    }

    @Test
    func `progress is read as a whole percentage`() {
        let label = CardAccessibility.label(title: "Up", kind: .movie, detail: nil, playedPercentage: 40.4, isPlayed: false)
        #expect(label == "Up, Movie, 40% watched")
    }

    @Test
    func `a started title never reads zero or a hundred percent`() {
        #expect(CardAccessibility.progress(playedPercentage: 0.2, isPlayed: false) == "1% watched")
        #expect(CardAccessibility.progress(playedPercentage: 99.7, isPlayed: false) == "99% watched")
        #expect(CardAccessibility.progress(playedPercentage: 0, isPlayed: false) == nil)
        #expect(CardAccessibility.progress(playedPercentage: nil, isPlayed: false) == nil)
    }

    @Test
    func `watched wins over a percentage`() {
        #expect(CardAccessibility.progress(playedPercentage: 35, isPlayed: true) == "Watched")
        #expect(CardAccessibility.progress(playedPercentage: nil, isPlayed: true) == "Watched")
    }

    @Test
    func `an episode reads its show, kind, numbers, title and progress`() {
        let detail = CardAccessibility.episodeDetail(seasonNumber: 3, episodeNumber: 10, episodeTitle: "Magic")
        #expect(detail == "Season 3, Episode 10, Magic")

        let label = CardAccessibility.label(title: "Bluey", kind: .episode, detail: detail, playedPercentage: 52, isPlayed: false)
        #expect(label == "Bluey, Episode, Season 3, Episode 10, Magic, 52% watched")
    }

    @Test
    func `episode detail leaves out what is missing`() {
        #expect(CardAccessibility.episodeDetail(seasonNumber: nil, episodeNumber: 4, episodeTitle: " ") == "Episode 4")
        #expect(CardAccessibility.episodeDetail(seasonNumber: 2, episodeNumber: nil, episodeTitle: nil) == "Season 2")
        #expect(CardAccessibility.episodeDetail(seasonNumber: nil, episodeNumber: nil, episodeTitle: nil) == nil)
    }

    @Test
    func `a season is read by its own name, not the word season`() {
        let named = CardAccessibility.label(title: "Bluey", kind: .season, detail: "Season 3", playedPercentage: nil, isPlayed: false)
        #expect(named == "Bluey, Season 3")

        let unnamed = CardAccessibility.label(title: "Bluey", kind: .season, detail: nil, playedPercentage: nil, isPlayed: false)
        #expect(unnamed == "Bluey, Season")
    }

    @Test
    func `kinds without a word read only the title`() {
        let label = CardAccessibility.label(title: "Holiday 2024", kind: .other, detail: nil, playedPercentage: nil, isPlayed: false)
        #expect(label == "Holiday 2024")
    }

    @Test
    func `blank parts are left out`() {
        let label = CardAccessibility.label(title: " ", kind: .series, detail: "  ", playedPercentage: nil, isPlayed: false)
        #expect(label == "TV show")
    }

    @Test
    func `item types map to kinds`() {
        #expect(CardAccessibility.Kind(itemType: "Movie") == .movie)
        #expect(CardAccessibility.Kind(itemType: "Series") == .series)
        #expect(CardAccessibility.Kind(itemType: "Season") == .season)
        #expect(CardAccessibility.Kind(itemType: "Episode") == .episode)
        #expect(CardAccessibility.Kind(itemType: "BoxSet") == .collection)
        #expect(CardAccessibility.Kind(itemType: "Person") == .person)
        #expect(CardAccessibility.Kind(itemType: "Video") == .video)
        #expect(CardAccessibility.Kind(itemType: "MusicVideo") == .video)
        #expect(CardAccessibility.Kind(itemType: "Folder") == .other)
        #expect(CardAccessibility.Kind(itemType: nil) == .other)
    }

    @Test
    func `a series is a TV show, as on Search's badge`() {
        #expect(CardAccessibility.Kind.series.spokenName == SearchCombinedRow.badge(forItemType: "Series"))
        #expect(CardAccessibility.Kind.movie.spokenName == SearchCombinedRow.badge(forItemType: "Movie"))
    }
}
