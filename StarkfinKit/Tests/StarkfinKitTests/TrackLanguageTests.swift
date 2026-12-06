//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct TrackLanguageTests {

    // MARK: - Codes (spec rule 2: normalised on both sides)

    @Test(arguments: ["en", "eng", "ENG", " eng ", "English", "english"])
    func `every spelling of English is eng`(tag: String) {
        #expect(TrackLanguage.code(tag) == "eng")
    }

    @Test(arguments: [
        ("ger", "deu"), ("deu", "deu"), ("de", "deu"),
        ("fre", "fra"), ("fra", "fra"), ("fr", "fra"),
        ("dut", "nld"), ("nld", "nld"), ("nl", "nld"),
        ("chi", "zho"), ("zh", "zho"),
        ("mao", "mri"), ("mi", "mri"),
        ("jpn", "jpn"), ("ja", "jpn"),
    ])
    func `bibliographic, terminology and two-letter codes meet`(tag: String, code: String) {
        #expect(TrackLanguage.code(tag) == code)
    }

    @Test(arguments: [("pt-BR", "por"), ("en_US", "eng"), ("zh-Hans", "zho"), ("es-419", "spa")])
    func `only a region is cut`(tag: String, code: String) {
        #expect(TrackLanguage.code(tag) == code)
    }

    @Test(arguments: ["und", "UND", "mul", "zxx", "unknown", "undetermined", "", "  "])
    func `a tag that names no language has no code`(tag: String) {
        #expect(TrackLanguage.code(tag) == nil)
    }

    @Test
    func `no tag has no code`() {
        #expect(TrackLanguage.code(nil) == nil)
    }

    @Test(arguments: ["e", "engl", "englis", "en1", "eng sdh"])
    func `no match by prefix or by a broken tag`(tag: String) {
        #expect(TrackLanguage.code(tag) == nil)
    }

    // MARK: - Titles, only when the language is missing

    @Test(arguments: [
        ("English", "eng"), ("English SDH", "eng"), ("English (SDH)", "eng"), ("ENGLISH [Forced]", "eng"),
        ("Maori", "mri"), ("Māori", "mri"), ("Norwegian Bokmal", "nob"),
    ])
    func `a whole language name in the title stands in for a missing language`(title: String, code: String) {
        #expect(TrackLanguage.code(tag: nil, title: title) == code)
        #expect(TrackLanguage.code(tag: "und", title: title) == code)
    }

    @Test(arguments: ["Commentary for English learners", "English Commentary", "Director's commentary", "Track 1", ""])
    func `a title is never read loosely`(title: String) {
        #expect(TrackLanguage.code(tag: nil, title: title) == nil)
    }

    @Test
    func `a tag that names a language wins over the title`() {
        #expect(TrackLanguage.code(tag: "jpn", title: "English") == "jpn")
    }

    // MARK: - Streams

    @Test
    func `a stream's language is its tag, else its title`() {
        #expect(TrackSelectionStream(index: 1, language: "en").languageCode == "eng")
        #expect(TrackSelectionStream(index: 1, language: "und", title: "English").languageCode == "eng")
        #expect(TrackSelectionStream(index: 1, language: "und", title: "Stereo").languageCode == nil)
    }

    @Test
    func `commentary is a whole word in the title or display title`() {
        #expect(TrackSelectionStream(index: 1, title: "Director's Commentary").isCommentary)
        #expect(TrackSelectionStream(index: 1, displayTitle: "Commentary - English - AAC").isCommentary)
        #expect(!TrackSelectionStream(index: 1, title: "Commentaryless mix").isCommentary)
        #expect(!TrackSelectionStream(index: 1, title: "English").isCommentary)
    }
}
