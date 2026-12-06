//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct TrailerLabelsTests {

    @Test
    func `a trailer's own unique name is its label (NER-905)`() {
        let labels = TrailerLabels.titles(for: [
            TrailerInfo(name: "Official Trailer", source: .server(seconds: 151)),
            TrailerInfo(name: "Teaser", source: .online(url: "https://www.youtube.com/watch?v=abc")),
        ])

        #expect(labels == ["Official Trailer", "Teaser"])
    }

    @Test
    func `unnamed or plain "Trailer" ones are numbered, with their length or source`() {
        // The owner's menu read "Trailer, Trailer, Trailer".
        let labels = TrailerLabels.titles(for: [
            TrailerInfo(name: "Trailer", source: .server(seconds: 151)),
            TrailerInfo(name: nil, source: .online(url: "https://www.youtube.com/watch?v=abc")),
            TrailerInfo(name: "  trailer ", source: .online(url: "https://vimeo.com/123")),
        ])

        #expect(labels == ["Trailer 1 · 2:31", "Trailer 2 · YouTube", "Trailer 3 · Vimeo"])
    }

    @Test
    func `a name used twice is numbered too`() {
        let labels = TrailerLabels.titles(for: [
            TrailerInfo(name: "Official Trailer", source: .online(url: "https://youtu.be/a")),
            TrailerInfo(name: "official trailer", source: .online(url: "https://youtu.be/b")),
            TrailerInfo(name: "Behind the scenes", source: .server(seconds: nil)),
        ])

        #expect(labels == ["Trailer 1 · YouTube", "Trailer 2 · YouTube", "Behind the scenes"])
    }

    @Test
    func `the detail is left out when it's unknown`() {
        let labels = TrailerLabels.titles(for: [
            TrailerInfo(name: nil, source: .server(seconds: nil)),
            TrailerInfo(name: nil, source: .online(url: nil)),
        ])

        #expect(labels == ["Trailer 1", "Trailer 2"])
    }

    @Test
    func `an unknown site is named by its host, a long one by hours`() {
        let labels = TrailerLabels.titles(for: [
            TrailerInfo(name: nil, source: .online(url: "https://www.example.org/t.mp4")),
            TrailerInfo(name: nil, source: .server(seconds: 3723)),
        ])

        #expect(labels == ["Trailer 1 · example.org", "Trailer 2 · 1:02:03"])
    }

    @Test
    func `the app's own word for Trailer is used`() {
        let labels = TrailerLabels.titles(for: [TrailerInfo(name: "Bande-annonce", source: .server(seconds: 60))], word: "Bande-annonce")

        #expect(labels == ["Bande-annonce 1 · 1:00"])
    }
}
