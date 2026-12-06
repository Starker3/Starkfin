//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct SeriesTrackMemoryTests {

    private typealias Memory = SeriesTrackMemory<String>

    private let english = "eng subtitle"
    private let japanese = "jpn audio"

    // MARK: - Storing (owner, 26 Nov; NER-900)

    @Test
    func `a subtitle pick is stored whatever the profile's Remember settings`() {
        // The rules take no Remember setting at all: the series memory always stores.
        let memory = SeriesTrackMemoryRules.remembering(subtitle: .track(english), in: Memory())

        #expect(memory == Memory(subtitle: english))
    }

    @Test
    func `picking audio keeps the remembered subtitles, and the other way round`() {
        let start = Memory(audio: japanese, subtitle: english)

        #expect(SeriesTrackMemoryRules.remembering(audio: "eng audio", in: start) == Memory(audio: "eng audio", subtitle: english))
        #expect(SeriesTrackMemoryRules.remembering(subtitle: .off, in: start) == Memory(audio: japanese, subtitlesOff: true))
    }

    @Test
    func `a pick of neither kind changes nothing`() {
        let start = Memory(subtitle: english)

        #expect(SeriesTrackMemoryRules.remembering(in: start) == start)
    }

    @Test
    func `an episode's fallback, never picked, doesn't replace the series' choice`() {
        // E2 has no English subtitles, so it plays Off; the viewer then picks only the audio. The subtitles' Off was
        // that episode's fallback, not a choice, so English stays for E3.
        let start = Memory(subtitle: english)

        #expect(SeriesTrackMemoryRules.remembering(audio: japanese, in: start) == Memory(audio: japanese, subtitle: english))
    }

    @Test
    func `turning subtitles on again replaces Off`() {
        let start = Memory(subtitlesOff: true)

        #expect(SeriesTrackMemoryRules.remembering(subtitle: .track(english), in: start) == Memory(subtitle: english))
    }
}
