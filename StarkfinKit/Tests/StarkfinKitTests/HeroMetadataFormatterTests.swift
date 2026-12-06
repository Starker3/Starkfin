//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct HeroMetadataFormatterTests {

    @Test
    func `movie with everything`() {
        let metadata = HeroMetadata(
            kind: .movie,
            year: 2010,
            runtimeTicks: 70_800_000_000,
            officialRating: "PG-13",
            communityRating: 7.3,
            criticRating: 56
        )
        #expect(HeroMetadataFormatter.line(for: metadata) == "2010 · 1h 58m · PG-13 · ★ 7.3 · 56%")
    }

    @Test
    func `omits missing parts`() {
        #expect(HeroMetadataFormatter.line(for: HeroMetadata(kind: .movie, year: 1998)) == "1998")
        #expect(HeroMetadataFormatter.line(for: HeroMetadata(kind: .movie, communityRating: 8)) == "★ 8.0")
        #expect(HeroMetadataFormatter.line(for: HeroMetadata()) == "")
    }

    @Test
    func `ignores zero and blank values`() {
        let metadata = HeroMetadata(
            kind: .movie,
            year: 0,
            runtimeTicks: 0,
            officialRating: "  ",
            communityRating: 0,
            criticRating: 0
        )
        #expect(HeroMetadataFormatter.parts(for: metadata).isEmpty)
    }

    @Test
    func `rounds critic rating`() {
        #expect(HeroMetadataFormatter.line(for: HeroMetadata(kind: .movie, criticRating: 55.6)) == "56%")
    }

    @Test
    func `formats runtime`() {
        #expect(HeroMetadataFormatter.runtime(ticks: 27_000_000_000) == "45m")
        #expect(HeroMetadataFormatter.runtime(ticks: 72_000_000_000) == "2h")
        #expect(HeroMetadataFormatter.runtime(ticks: 70_800_000_000) == "1h 58m")
        #expect(HeroMetadataFormatter.runtime(ticks: 290_000_000) == nil)
        #expect(HeroMetadataFormatter.runtime(ticks: nil) == nil)
    }

    @Test
    func `series show seasons instead of runtime`() {
        let metadata = HeroMetadata(
            kind: .series,
            year: 2008,
            runtimeTicks: 27_000_000_000,
            seasonCount: 5,
            officialRating: "TV-MA",
            communityRating: 9.5
        )
        #expect(HeroMetadataFormatter.line(for: metadata) == "2008 · 5 Seasons · TV-MA · ★ 9.5")
    }

    @Test
    func `season count wording`() {
        #expect(HeroMetadataFormatter.seasons(1) == "1 Season")
        #expect(HeroMetadataFormatter.seasons(0) == nil)
        #expect(HeroMetadataFormatter.seasons(nil) == nil)
    }

    @Test
    func `episode leads with locator and title`() {
        let metadata = HeroMetadata(
            kind: .episode,
            year: 2023,
            runtimeTicks: 27_000_000_000,
            officialRating: "TV-14",
            communityRating: 8.1,
            seasonNumber: 2,
            episodeNumber: 3,
            episodeTitle: "The Riderless Horse"
        )
        #expect(HeroMetadataFormatter.line(for: metadata) == "S2:E3 · The Riderless Horse · 45m · TV-14 · ★ 8.1")
    }

    @Test
    func `movie ignores series and episode fields`() {
        let metadata = HeroMetadata(
            kind: .movie,
            year: 2001,
            seasonCount: 3,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot"
        )
        #expect(HeroMetadataFormatter.line(for: metadata) == "2001")
    }
}
