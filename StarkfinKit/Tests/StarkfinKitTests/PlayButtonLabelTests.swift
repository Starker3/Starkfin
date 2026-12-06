//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PlayButtonLabelTests {

    @Test
    func `movies play or resume`() {
        #expect(PlayButtonLabel.title(pageKind: .movie, seasonNumber: nil, episodeNumber: nil, playbackPositionTicks: nil) == "Play")
        #expect(PlayButtonLabel.title(pageKind: .movie, seasonNumber: nil, episodeNumber: nil, playbackPositionTicks: 0) == "Play")
        #expect(PlayButtonLabel
            .title(pageKind: .movie, seasonNumber: nil, episodeNumber: nil, playbackPositionTicks: 12_000_000) == "Resume")
    }

    @Test
    func `series name the next up episode`() {
        #expect(PlayButtonLabel
            .title(pageKind: .series, seasonNumber: 2, episodeNumber: 3, playbackPositionTicks: 9_000_000_000) == "Resume S2:E3")
        #expect(PlayButtonLabel.title(pageKind: .series, seasonNumber: 1, episodeNumber: 1, playbackPositionTicks: nil) == "Play S1:E1")
        #expect(PlayButtonLabel.title(pageKind: .series, seasonNumber: 0, episodeNumber: 4, playbackPositionTicks: nil) == "Play S0:E4")
    }

    @Test
    func `series without episode numbers fall back to the verb`() {
        #expect(PlayButtonLabel.title(pageKind: .series, seasonNumber: nil, episodeNumber: 3, playbackPositionTicks: nil) == "Play")
        #expect(PlayButtonLabel.title(pageKind: .series, seasonNumber: 2, episodeNumber: nil, playbackPositionTicks: 5) == "Resume")
    }

    @Test
    func `episode pages dont repeat their own number`() {
        #expect(PlayButtonLabel.title(pageKind: .episode, seasonNumber: 2, episodeNumber: 3, playbackPositionTicks: 5) == "Resume")
        #expect(PlayButtonLabel.title(pageKind: .episode, seasonNumber: 2, episodeNumber: 3, playbackPositionTicks: nil) == "Play")
    }
}
