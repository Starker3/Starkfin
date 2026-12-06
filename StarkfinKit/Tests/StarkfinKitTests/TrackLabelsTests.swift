//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

struct TrackLabelsTests {

    private func titles(_ choices: [TrackChoice]) -> [String?] {
        choices.map(\.title)
    }

    // MARK: Audio

    @Test
    func `stereo audio is just the language`() {
        let track = TrackStream(
            index: 1,
            language: "English",
            title: "English - Dolby Digital+ - Stereo - Default",
            channelLayout: "stereo",
            channels: 2,
            codec: "eac3",
            isDefault: true
        )

        #expect(TrackLabels.audio([track]) == [TrackChoice(index: 1, title: "English")])
    }

    @Test
    func `surround audio does not name its layout unless it must`() {
        let fiveOne = TrackStream(index: 1, language: "English", channelLayout: "5.1(side)", channels: 6)
        let sevenOne = TrackStream(index: 2, language: "French", channelLayout: "7.1", channels: 8)
        let fromCount = TrackStream(index: 3, language: "German", channels: 6)
        let mono = TrackStream(index: 4, language: "Italian", channelLayout: "mono", channels: 1)

        #expect(titles(TrackLabels.audio([fiveOne, sevenOne, fromCount, mono])) == [
            "English",
            "French",
            "German",
            "Italian",
        ])
    }

    @Test
    func `commentary and audio description are named`() {
        let commentary = TrackStream(index: 2, language: "English", title: "Director's Commentary", channelLayout: "stereo")
        let flagged = TrackStream(index: 3, language: "English", isCommentary: true)
        let described = TrackStream(index: 4, language: "English", isAudioDescription: true)

        #expect(titles(TrackLabels.audio([commentary])) == ["English (Commentary)"])
        #expect(titles(TrackLabels.audio([flagged])) == ["English (Commentary)"])
        #expect(titles(TrackLabels.audio([described])) == ["English (Audio Description)"])
    }

    @Test
    func `commentary does not add the surround layout`() {
        let track = TrackStream(index: 2, language: "English", title: "Commentary", channelLayout: "5.1")

        #expect(titles(TrackLabels.audio([track])) == ["English (Commentary)"])
    }

    @Test
    func `audio without a language falls back to its title`() {
        let titled = TrackStream(index: 1, title: "  Original Mix  ", channelLayout: "5.1")
        let bare = TrackStream(index: 2)

        // An untagged track with nothing at all is "Unknown".
        #expect(titles(TrackLabels.audio([titled, bare])) == ["Original Mix", "Unknown"])
    }

    @Test
    func `tracks with neither language nor title are unknown, never their codec`() {
        let surround = TrackStream(index: 1, channelLayout: "5.1", channels: 6, codec: "ac3")
        let stereo = TrackStream(index: 2, channelLayout: "stereo", channels: 2, codec: "aac")
        #expect(titles(TrackLabels.audio([surround, stereo])) == ["Unknown · 5.1", "Unknown · Stereo"])

        let external = TrackStream(index: 3, codec: "subrip")
        let sdh = TrackStream(index: 4, codec: "subrip", isHearingImpaired: true)
        #expect(titles(TrackLabels.subtitles([external, sdh])) == ["Unknown", "Unknown (SDH)"])
    }

    @Test
    func `identical unknown tracks are numbered`() {
        let one = TrackStream(index: 1, codec: "subrip")
        let two = TrackStream(index: 2, codec: "subrip")

        #expect(titles(TrackLabels.subtitles([one, two])) == ["Unknown 1", "Unknown 2"])
    }

    @Test
    func `colliding audio labels add every layout where they differ, never the codec`() {
        let dolby = TrackStream(index: 1, language: "English", channelLayout: "5.1", codec: "eac3")
        let dts = TrackStream(index: 2, language: "English", channelLayout: "5.1", codec: "dts")
        let stereo = TrackStream(index: 3, language: "English", channelLayout: "stereo", codec: "aac")

        // Stereo is named too, and the number goes on the language, before the layout.
        #expect(titles(TrackLabels.audio([dolby, dts, stereo])) == [
            "English 1 · 5.1",
            "English 2 · 5.1",
            "English · Stereo",
        ])
    }

    @Test
    func `a numbered track keeps its qualifier after the number`() {
        let first = TrackStream(index: 1, language: "English", isCommentary: true)
        let second = TrackStream(index: 2, language: "English", isCommentary: true)

        #expect(titles(TrackLabels.audio([first, second])) == ["English 1 (Commentary)", "English 2 (Commentary)"])
    }

    @Test
    func `layout names cover mono, stereo and the digits`() {
        #expect(TrackLabels.layoutName(layout: "stereo", channels: 2) == "Stereo")
        #expect(TrackLabels.layoutName(layout: "2.0", channels: nil) == "Stereo")
        #expect(TrackLabels.layoutName(layout: "mono", channels: 1) == "Mono")
        #expect(TrackLabels.layoutName(layout: "1.0", channels: nil) == "Mono")
        #expect(TrackLabels.layoutName(layout: "5.1(side)", channels: 6) == "5.1")
        #expect(TrackLabels.layoutName(layout: "7.1", channels: 8) == "7.1")
        #expect(TrackLabels.layoutName(layout: nil, channels: 6) == "5.1")
        #expect(TrackLabels.layoutName(layout: nil, channels: 2) == "Stereo")
        #expect(TrackLabels.layoutName(layout: nil, channels: nil) == nil)
    }

    @Test
    func `tracks with the same layout are numbered, not given a layout`() {
        let first = TrackStream(index: 1, language: "English", channelLayout: "5.1")
        let second = TrackStream(index: 2, language: "English", channelLayout: "5.1")

        #expect(titles(TrackLabels.audio([first, second])) == ["English 1", "English 2"])
    }

    @Test
    func `labels that still collide are numbered`() {
        let first = TrackStream(index: 1, language: "English", codec: "aac")
        let second = TrackStream(index: 2, language: "English", codec: "aac")
        let third = TrackStream(index: 5, language: "English", codec: "ac3")

        #expect(titles(TrackLabels.audio([first, second, third])) == [
            "English 1",
            "English 2",
            "English 3",
        ])
    }

    @Test
    func `the codec is never added`() {
        let first = TrackStream(index: 1, language: "English", codec: "aac")
        let second = TrackStream(index: 2, language: "English", codec: "aac")

        #expect(titles(TrackLabels.audio([first, second])) == ["English 1", "English 2"])
    }

    @Test
    func `colliding labels use the tracks own titles first`() {
        let signs = TrackStream(index: 3, language: "English", title: "Signs & Songs", codec: "ass")
        let full = TrackStream(index: 4, language: "English", title: "Full", codec: "subrip")

        // The titles tell them apart, so the codec isn't needed.
        #expect(titles(TrackLabels.subtitles([signs, full])) == ["English · Signs & Songs", "English · Full"])
    }

    @Test
    func `titles that do not tell tracks apart are skipped`() {
        // Same title on both, and a title that only restates the language.
        let first = TrackStream(index: 1, language: "English", title: "Stereo Mix", codec: "aac")
        let second = TrackStream(index: 2, language: "English", title: "stereo mix", codec: "ac3")
        let third = TrackStream(index: 3, language: "French", title: "French", codec: "aac")
        let fourth = TrackStream(index: 4, language: "French", codec: "ac3")

        #expect(titles(TrackLabels.audio([first, second, third, fourth])) == [
            "English 1",
            "English 2",
            "French 1",
            "French 2",
        ])

        // A title that only repeats the language and the kind adds nothing.
        let tagged = TrackStream(index: 5, language: "English", title: "English [SDH]", codec: "subrip")
        let flagged = TrackStream(index: 6, language: "English", codec: "pgssub", isHearingImpaired: true)
        #expect(titles(TrackLabels.subtitles([tagged, flagged])) == ["English 1", "English 2"])
    }

    @Test
    func `audio without a language keeps its qualifiers`() {
        let commentary = TrackStream(index: 1, title: "Director", channelLayout: "5.1", isCommentary: true)
        let described = TrackStream(index: 2, title: "Alt Mix", isAudioDescription: true)
        // The title already says it: not repeated.
        let named = TrackStream(index: 3, title: "Commentary", isCommentary: true)

        #expect(titles(TrackLabels.audio([commentary, described, named])) == [
            "Director (Commentary)",
            "Alt Mix (Audio Description)",
            "Commentary",
        ])
    }

    @Test
    func `language names are capitalised for the locale`() {
        let french = TrackStream(index: 1, language: "anglais")
        let turkish = TrackStream(index: 2, language: "ingilizce")

        #expect(titles(TrackLabels.audio([french], locale: Locale(identifier: "fr_FR"))) == ["Anglais"])
        #expect(titles(TrackLabels.subtitles([turkish], locale: Locale(identifier: "tr_TR"))) == ["İngilizce"])
        // Titles used in place of a language are left as they are.
        #expect(titles(TrackLabels.audio([TrackStream(index: 3, title: "original mix")])) == ["original mix"])
    }

    // MARK: Subtitles

    @Test
    func `subtitles name the language and their kind`() {
        let plain = TrackStream(index: 3, language: "English", title: "English - SUBRIP", codec: "subrip")
        let sdh = TrackStream(index: 4, language: "Spanish", codec: "subrip", isHearingImpaired: true)
        let forced = TrackStream(index: 5, language: "French", codec: "subrip", isForced: true)

        #expect(TrackLabels.subtitles([plain, sdh, forced]) == [
            TrackChoice(index: 3, title: "English"),
            TrackChoice(index: 4, title: "Spanish"),
            TrackChoice(index: 5, title: "French (Forced)"),
        ])
    }

    @Test
    func `subtitle kinds are read from the title too`() {
        let sdh = TrackStream(index: 3, language: "English", title: "English [SDH]")
        let forced = TrackStream(index: 4, language: "English", title: "Forced")
        let both = TrackStream(index: 5, language: "German", title: "SDH", isForced: true)

        #expect(titles(TrackLabels.subtitles([sdh, forced, both])) == [
            "English",
            "English (Forced)",
            "German (Forced)",
        ])
    }

    @Test
    func `a title does not repeat a qualifier the label already carries`() {
        let signs = TrackStream(index: 1, language: "English", title: "Signs & Songs (Forced)", isForced: true)
        let dialogue = TrackStream(index: 2, language: "English", title: "Dialogue [Forced]", isForced: true)
        let commentary = TrackStream(index: 3, language: "English", title: "Director - Commentary")
        let other = TrackStream(index: 4, language: "English", title: "Cast Commentary", isCommentary: true)

        #expect(titles(TrackLabels.subtitles([signs, dialogue])) == [
            "English (Forced) · Signs & Songs",
            "English (Forced) · Dialogue",
        ])
        #expect(titles(TrackLabels.audio([commentary, other])) == [
            "English (Commentary) · Director",
            "English (Commentary) · Cast",
        ])
    }

    @Test
    func `title words inside other words are not kinds`() {
        let track = TrackStream(index: 3, language: "English", title: "Unforced errors")

        #expect(titles(TrackLabels.subtitles([track])) == ["English"])
    }

    @Test
    func `walkthrough subtitles stay apart`() {
        // From the walkthrough: "English - Hearing Impaired - SUBRIP" and "British (SDH) - English - SUBRIP".
        let hearingImpaired = TrackStream(index: 2, language: "English", codec: "subrip", isHearingImpaired: true)
        let british = TrackStream(index: 3, language: "English", title: "British (SDH)", codec: "subrip")
        let pgs = TrackStream(index: 4, language: "English", codec: "PGSSUB")

        // British's own title tells the two SDH tracks apart; both are SRT, so no codec.
        #expect(titles(TrackLabels.subtitles([hearingImpaired, british, pgs])) == [
            "English (SDH)",
            "English (SDH) · British",
            "English",
        ])
    }

    @Test
    func `no format is shown, known or not`() {
        let first = TrackStream(index: 1, language: "English", codec: "mov_text")
        let second = TrackStream(index: 2, language: "English", codec: "xsub")

        #expect(titles(TrackLabels.subtitles([first, second])) == ["English 1", "English 2"])
    }

    @Test
    func `blank languages count as missing`() {
        let track = TrackStream(index: 1, language: "  ", title: "Signs & Songs")

        #expect(titles(TrackLabels.subtitles([track])) == ["Signs & Songs"])
    }

    @Test
    func `subtitles without a language keep their qualifiers`() {
        let forced = TrackStream(index: 1, title: "Signs & Songs", isForced: true)
        let sdh = TrackStream(index: 2, title: "Full", isHearingImpaired: true)
        let both = TrackStream(index: 3, title: "Dialogue", isForced: true, isHearingImpaired: true)
        // The title already says it: not repeated.
        let named = TrackStream(index: 4, title: "Forced", isForced: true)

        #expect(titles(TrackLabels.subtitles([forced, sdh, both, named])) == [
            "Signs & Songs (Forced)",
            "Full",
            "Dialogue (Forced)",
            "Forced",
        ])
    }

    // MARK: Format text (NER-1064)

    @Test
    func `a title that only names a format is not a name`() {
        // Jellyfin's own "English - SUBRIP" and codec titles never reach a menu.
        let subrip = TrackStream(index: 1, language: "English", title: "English - SUBRIP", codec: "subrip")
        let pgs = TrackStream(index: 2, language: "English", title: "PGSSUB", codec: "pgssub")
        #expect(titles(TrackLabels.subtitles([subrip, pgs])) == ["English 1", "English 2"])

        let dolby = TrackStream(index: 3, language: "English", title: "English - Dolby Digital+ - 5.1 - Default", codec: "eac3")
        let dts = TrackStream(index: 4, language: "English", title: "DTS-HD MA 5.1", codec: "dts")
        #expect(titles(TrackLabels.audio([dolby, dts])) == ["English 1", "English 2"])

        #expect(TrackLabels.isFormatOnly("SubRip"))
        #expect(TrackLabels.isFormatOnly("Dolby Digital+ - Stereo"))
        #expect(!TrackLabels.isFormatOnly("Signs & Songs"))
        #expect(!TrackLabels.isFormatOnly("Director's Cut"))
    }

    @Test
    func `a track with no language and a format title is unknown`() {
        let subrip = TrackStream(index: 1, title: "SUBRIP", codec: "subrip")
        let audio = TrackStream(index: 2, title: "AC3 5.1", channelLayout: "5.1", codec: "ac3")

        #expect(titles(TrackLabels.subtitles([subrip])) == ["Unknown"])
        #expect(titles(TrackLabels.audio([audio])) == ["Unknown"])
    }

    @Test
    func `same-language tracks are told apart by a useful title, else the layout, else a number`() {
        let stereo = TrackStream(index: 1, language: "English", channelLayout: "stereo", channels: 2)
        let surround = TrackStream(index: 2, language: "English", channelLayout: "5.1(side)", channels: 6)
        #expect(titles(TrackLabels.audio([stereo, surround])) == ["English · Stereo", "English · 5.1"])

        let kids = TrackStream(index: 3, language: "English", title: "Kids Mix")
        let normal = TrackStream(index: 4, language: "English", title: "Original")
        #expect(titles(TrackLabels.audio([kids, normal])) == ["English · Kids Mix", "English · Original"])
    }

    // MARK: Rulings (NER-1064)

    @Test
    func `forced always shows, even alone in its language`() {
        let forced = TrackStream(index: 1, language: "English", isForced: true)
        let french = TrackStream(index: 2, language: "French", title: "Forced")

        #expect(titles(TrackLabels.subtitles([forced, french])) == ["English (Forced)", "French (Forced)"])
    }

    @Test
    func `sdh shows only where it tells tracks apart`() {
        let alone = TrackStream(index: 1, language: "Spanish", isHearingImpaired: true)
        #expect(titles(TrackLabels.subtitles([alone])) == ["Spanish"])

        let plain = TrackStream(index: 2, language: "English")
        let sdh = TrackStream(index: 3, language: "English", isHearingImpaired: true)
        #expect(titles(TrackLabels.subtitles([plain, sdh])) == ["English", "English (SDH)"])

        // A forced SDH track is already told apart by "(Forced)".
        let forcedSDH = TrackStream(index: 4, language: "English", isForced: true, isHearingImpaired: true)
        #expect(titles(TrackLabels.subtitles([plain, sdh, forcedSDH])) == ["English", "English (SDH)", "English (Forced)"])

        // Two SDH tracks: SDH doesn't tell them apart, so they're numbered.
        let second = TrackStream(index: 5, language: "German", isHearingImpaired: true)
        let third = TrackStream(index: 6, language: "German", isHearingImpaired: true)
        #expect(titles(TrackLabels.subtitles([second, third])) == ["German 1", "German 2"])
    }

    @Test
    func `tracks that still read the same are numbered from one`() {
        let first = TrackStream(index: 1, language: "English")
        let second = TrackStream(index: 2, language: "English")
        let french = TrackStream(index: 3, language: "French")

        #expect(titles(TrackLabels.audio([first, second, french])) == ["English 1", "English 2", "French"])
        #expect(titles(TrackLabels.subtitles([first, second, french])) == ["English 1", "English 2", "French"])
    }
}
