//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct EpisodeCardLabelTests {

    @Test
    func `episodes are named by their show`() {
        let label = EpisodeCardLabel.label(seriesName: "Bluey", seasonNumber: 3, episodeNumber: 10, episodeTitle: "Magic")

        #expect(label == EpisodeCardLabel(title: "Bluey", subtitle: "S3:E10 · Magic"))
    }

    @Test
    func `missing parts are left out`() {
        #expect(EpisodeCardLabel.label(seriesName: "Bluey", seasonNumber: 3, episodeNumber: 10, episodeTitle: "  ")
            == EpisodeCardLabel(title: "Bluey", subtitle: "S3:E10"))
        #expect(EpisodeCardLabel.label(seriesName: "Bluey", seasonNumber: nil, episodeNumber: 10, episodeTitle: "Magic")
            == EpisodeCardLabel(title: "Bluey", subtitle: "Magic"))
        #expect(EpisodeCardLabel.label(seriesName: " Bluey ", seasonNumber: nil, episodeNumber: nil, episodeTitle: nil)
            == EpisodeCardLabel(title: "Bluey", subtitle: nil))
    }

    @Test
    func `no show name keeps the upstream label`() {
        #expect(EpisodeCardLabel.label(seriesName: nil, seasonNumber: 3, episodeNumber: 10, episodeTitle: "Magic") == nil)
        #expect(EpisodeCardLabel.label(seriesName: "  ", seasonNumber: 3, episodeNumber: 10, episodeTitle: "Magic") == nil)
    }

    // MARK: Seasons

    @Test
    func `seasons are named by their show`() {
        #expect(EpisodeCardLabel.season(seriesName: "Angelina Ballerina", seasonName: "Season 3")
            == EpisodeCardLabel(title: "Angelina Ballerina", subtitle: "Season 3"))
        // UK-style season names are kept as the server sends them.
        #expect(EpisodeCardLabel.season(seriesName: " Gabby's Dollhouse ", seasonName: "Series 12 ")
            == EpisodeCardLabel(title: "Gabby's Dollhouse", subtitle: "Series 12"))
    }

    @Test
    func `a season without a name keeps just the show`() {
        #expect(EpisodeCardLabel.season(seriesName: "Bluey", seasonName: nil) == EpisodeCardLabel(title: "Bluey", subtitle: nil))
        #expect(EpisodeCardLabel.season(seriesName: "Bluey", seasonName: "  ") == EpisodeCardLabel(title: "Bluey", subtitle: nil))
    }

    @Test
    func `a season without a show name keeps the upstream label`() {
        #expect(EpisodeCardLabel.season(seriesName: nil, seasonName: "Season 3") == nil)
        #expect(EpisodeCardLabel.season(seriesName: "  ", seasonName: "Season 3") == nil)
    }
}
