//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct TrackMemoryMatchingTests {

    private typealias Stream = TrackSelectionStream
    private typealias Selection = TrackMemoryMatching.Selection

    private let dub = Stream(index: 1, language: "eng", title: "English", codec: "ac3", channels: 6)
    private let englishSubtitles = Stream(index: 5, language: "eng", title: "English")

    // MARK: - Matching (rule 4)

    @Test
    func `the same language matches whatever its spelling and index`() {
        let episode = [Stream(index: 3, language: "jpn"), Stream(index: 4, language: "en", codec: "ac3", channels: 6)]

        #expect(TrackMemoryMatching.match(dub, in: episode, defaultIndex: 3) == 4)
    }

    @Test
    func `the forced flag must be the same`() {
        let forced = Stream(index: 7, language: "eng", isForced: true)

        #expect(TrackMemoryMatching.match(englishSubtitles, in: [forced], defaultIndex: nil) == nil)
        #expect(TrackMemoryMatching.match(forced, in: [Stream(index: 8, language: "eng")], defaultIndex: nil) == nil)
    }

    @Test
    func `never an SDH or commentary track unless the remembered one was one`() {
        let sdh = Stream(index: 6, language: "eng", isHearingImpaired: true)
        let commentary = Stream(index: 2, language: "eng", title: "Director's Commentary")

        #expect(TrackMemoryMatching.match(englishSubtitles, in: [sdh], defaultIndex: nil) == nil)
        #expect(TrackMemoryMatching.match(dub, in: [commentary], defaultIndex: nil) == nil)
        #expect(TrackMemoryMatching.match(Stream(index: 9, language: "eng", isHearingImpaired: true), in: [sdh], defaultIndex: nil) == 6)
        #expect(TrackMemoryMatching.match(commentary, in: [Stream(index: 3, language: "eng", title: "Commentary")], defaultIndex: nil) == 3)
    }

    @Test
    func `a remembered SDH track prefers SDH but takes plain subtitles when that's all there is`() {
        let rememberedSDH = Stream(index: 9, language: "eng", isHearingImpaired: true)
        let both = [Stream(index: 5, language: "eng"), Stream(index: 6, language: "eng", isHearingImpaired: true)]

        #expect(TrackMemoryMatching.match(rememberedSDH, in: both, defaultIndex: 5) == 6)
        #expect(TrackMemoryMatching.match(rememberedSDH, in: [Stream(index: 5, language: "eng")], defaultIndex: nil) == 5)
    }

    @Test
    func `then title, hearing-impaired flag, codec and channels`() {
        let stereo = Stream(index: 3, language: "eng", codec: "aac", channels: 2)
        let surround = Stream(index: 4, language: "eng", codec: "ac3", channels: 6)
        let titled = Stream(index: 5, language: "eng", title: "English", codec: "aac", channels: 2)

        #expect(TrackMemoryMatching.match(dub, in: [stereo, surround], defaultIndex: 3) == 4)
        #expect(TrackMemoryMatching.match(dub, in: [surround, titled], defaultIndex: nil) == 5)
    }

    @Test
    func `ties go to the server's default, then the default flag, then the file's order`() {
        let first = Stream(index: 3, language: "eng")
        let flagged = Stream(index: 4, language: "eng", isDefault: true)
        let remembered = Stream(index: 9, language: "eng")

        #expect(TrackMemoryMatching.match(remembered, in: [first, flagged], defaultIndex: 3) == 3)
        #expect(TrackMemoryMatching.match(remembered, in: [first, flagged], defaultIndex: nil) == 4)
        #expect(TrackMemoryMatching.match(remembered, in: [first, Stream(index: 5, language: "eng")], defaultIndex: nil) == 3)
    }

    @Test
    func `an untagged track matches only an untagged one with the same title`() {
        let remembered = Stream(index: 1, language: "und", title: "Main")

        #expect(TrackMemoryMatching.match(remembered, in: [Stream(index: 2, language: "eng", title: "Main")], defaultIndex: nil) == nil)
        #expect(TrackMemoryMatching.match(
            remembered,
            in: [Stream(index: 2, title: "Other"), Stream(index: 3, title: "main")],
            defaultIndex: nil
        ) == 3)
    }

    @Test
    func `case i: a language missing from the episode matches nothing`() {
        #expect(TrackMemoryMatching.match(dub, in: [Stream(index: 1, language: "jpn")], defaultIndex: 1) == nil)
    }

    // MARK: - Applying a remembered choice (rule 4)

    @Test
    func `case i: when the remembered audio is missing, neither part applies`() {
        let episode = [Stream(index: 1, language: "jpn", isDefault: true)]

        let offAfterDub = TrackMemoryMatching.selection(
            audio: dub, subtitle: nil, subtitlesOff: true,
            audioStreams: episode, subtitleStreams: [englishSubtitles],
            defaultAudioIndex: 1, defaultSubtitleIndex: 5
        )
        let subtitleAfterDub = TrackMemoryMatching.selection(
            audio: dub, subtitle: englishSubtitles, subtitlesOff: false,
            audioStreams: episode, subtitleStreams: [englishSubtitles],
            defaultAudioIndex: 1, defaultSubtitleIndex: nil
        )

        #expect(offAfterDub == Selection())
        #expect(subtitleAfterDub == Selection())
    }

    @Test
    func `when the remembered audio is there, both parts apply`() {
        let episode = [Stream(index: 1, language: "jpn"), Stream(index: 2, language: "eng", title: "English")]

        let offWithDub = TrackMemoryMatching.selection(
            audio: dub, subtitle: nil, subtitlesOff: true,
            audioStreams: episode, subtitleStreams: [englishSubtitles],
            defaultAudioIndex: 1, defaultSubtitleIndex: 5
        )

        #expect(offWithDub == Selection(audio: 2, subtitle: -1))
    }

    @Test
    func `a choice with no audio part applies its subtitle part alone`() {
        let off = TrackMemoryMatching.selection(
            audio: nil, subtitle: nil, subtitlesOff: true,
            audioStreams: [], subtitleStreams: [englishSubtitles],
            defaultAudioIndex: nil, defaultSubtitleIndex: 5
        )
        let english = TrackMemoryMatching.selection(
            audio: nil, subtitle: englishSubtitles, subtitlesOff: false,
            audioStreams: [], subtitleStreams: [Stream(index: 8, language: "en")],
            defaultAudioIndex: nil, defaultSubtitleIndex: nil
        )

        #expect(off == Selection(subtitle: -1))
        #expect(english == Selection(subtitle: 8))
    }

    @Test
    func `a subtitle language missing from the episode leaves the subtitle to the episode's rules`() {
        let selection = TrackMemoryMatching.selection(
            audio: nil, subtitle: englishSubtitles, subtitlesOff: false,
            audioStreams: [], subtitleStreams: [Stream(index: 8, language: "fra")],
            defaultAudioIndex: nil, defaultSubtitleIndex: nil
        )

        #expect(selection == Selection())
    }
}
