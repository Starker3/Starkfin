//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct HeroMetadataEndsAtTests {

    @Test
    func `ends at comes last for movies`() {
        let metadata = HeroMetadata(
            kind: .movie,
            year: 2010,
            runtimeTicks: 70_800_000_000,
            officialRating: "PG-13",
            communityRating: 7.3,
            criticRating: 56,
            endsAt: "Ends at 22:58"
        )
        #expect(HeroMetadataFormatter.line(for: metadata) == "2010 · 1h 58m · PG-13 · ★ 7.3 · 56% · Ends at 22:58")
    }

    @Test
    func `ends at comes last for episodes`() {
        let metadata = HeroMetadata(
            kind: .episode,
            runtimeTicks: 27_000_000_000,
            seasonNumber: 2,
            episodeNumber: 3,
            episodeTitle: "The Riderless Horse",
            endsAt: "Ends at 21:45"
        )
        #expect(HeroMetadataFormatter.line(for: metadata) == "S2:E3 · The Riderless Horse · 45m · Ends at 21:45")
    }

    @Test
    func `series never show ends at`() {
        let metadata = HeroMetadata(kind: .series, year: 2008, seasonCount: 5, endsAt: "Ends at 21:45")
        #expect(HeroMetadataFormatter.line(for: metadata) == "2008 · 5 Seasons")
    }

    @Test
    func `blank ends at is ignored`() {
        #expect(HeroMetadataFormatter.line(for: HeroMetadata(kind: .movie, year: 1998, endsAt: " ")) == "1998")
    }
}
