//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

/// Mirrors the parameterised style of Jellyfin 12.4's `MediaStreamSelectorTests`, which has no subtitle cases of its
/// own: every mode, plus the trace's library cases (c to h) and the spec's three departures.
struct SubtitleRuleTests {

    private typealias Stream = TrackSelectionStream

    private let englishAudio = Stream(index: 1, language: "eng", isDefault: true)
    private let japaneseAudio = Stream(index: 2, language: "jpn", isDefault: true)
    private let untaggedAudio = Stream(index: 1, language: "und")

    private func index(
        _ subtitles: [Stream],
        _ mode: SubtitleRuleMode,
        preferring language: String? = "eng",
        audio: Stream?
    ) -> Int? {
        SubtitleRule.defaultSubtitleIndex(in: subtitles, mode: mode, preferredLanguage: language, audio: audio)
    }

    // MARK: - None

    @Test(arguments: [nil, "eng"] as [String?])
    func `None turns nothing on, whatever the flags`(language: String?) {
        let subtitles = [Stream(index: 3, language: "eng", isDefault: true, isForced: true, isExternal: true)]

        #expect(index(subtitles, .none, preferring: language, audio: japaneseAudio) == nil)
    }

    // MARK: - Default

    @Test
    func `case f: Default takes the first external, default or forced track, in any language`() {
        let defaultJapanese = [Stream(index: 3, language: "eng"), Stream(index: 4, language: "jpn", isDefault: true)]
        let sidecarBeatsForced = [Stream(index: 3, language: "eng", isForced: true), Stream(index: 9, language: "eng", isExternal: true)]

        #expect(index(defaultJapanese, .default, audio: englishAudio) == 4)
        #expect(index(sidecarBeatsForced, .default, audio: englishAudio) == 9)
    }

    @Test
    func `Default with nothing flagged turns nothing on`() {
        #expect(index([Stream(index: 3, language: "eng"), Stream(index: 4, language: "fra")], .default, audio: japaneseAudio) == nil)
    }

    @Test
    func `case g: a full English track flagged default is on in Default, off in Smart and Only forced`() {
        let subtitles = [Stream(index: 3, language: "eng", isDefault: true)]

        #expect(index(subtitles, .default, audio: englishAudio) == 3)
        #expect(index(subtitles, .smart, audio: englishAudio) == nil)
        #expect(index(subtitles, .onlyForced, audio: englishAudio) == nil)
        #expect(index(subtitles, .smart, preferring: nil, audio: englishAudio) == 3)
    }

    // MARK: - Smart

    @Test
    func `case c: Smart on the foreign original turns on the full English track, not the forced one`() {
        let subtitles = [Stream(index: 3, language: "eng", isForced: true), Stream(index: 4, language: "eng")]

        #expect(index(subtitles, .smart, audio: japaneseAudio) == 4)
    }

    @Test
    func `Smart takes a forced track first when it's default-flagged or external`() {
        let defaultForced = [Stream(index: 4, language: "eng"), Stream(index: 3, language: "eng", isDefault: true, isForced: true)]
        let externalForced = [Stream(index: 4, language: "eng"), Stream(index: 9, language: "eng", isForced: true, isExternal: true)]

        #expect(index(defaultForced, .smart, audio: japaneseAudio) == 3)
        #expect(index(externalForced, .smart, audio: japaneseAudio) == 9)
    }

    @Test
    func `case c: Smart on the English dub behaves as Only forced`() {
        let withForced = [Stream(index: 3, language: "eng"), Stream(index: 4, language: "eng", isForced: true)]
        let withoutForced = [Stream(index: 3, language: "eng")]
        let dub = Stream(index: 5, language: "eng")

        #expect(index(withForced, .smart, audio: dub) == 4)
        #expect(index(withoutForced, .smart, audio: dub) == nil)
    }

    @Test
    func `Smart with no subtitle in the preferred language turns nothing on`() {
        #expect(index([Stream(index: 3, language: "fra")], .smart, audio: japaneseAudio) == nil)
    }

    @Test
    func `Smart with no preferred language turns on the first track for foreign audio, as Jellyfin's wildcard`() {
        let subtitles = [Stream(index: 3, language: "fra"), Stream(index: 4, language: "eng")]

        #expect(index(subtitles, .smart, preferring: nil, audio: japaneseAudio) == 3)
        #expect(index(subtitles, .smart, preferring: "", audio: japaneseAudio) == 3)
    }

    // MARK: - Departures (spec rule 2)

    @Test
    func `case e: "en" and "eng" are the same language on both sides`() {
        let enAudio = Stream(index: 1, language: "en")
        let enSubtitles = [Stream(index: 3, language: "en"), Stream(index: 4, language: "en", isForced: true)]

        // English audio tagged "en" isn't foreign: forced only.
        #expect(index(enSubtitles, .smart, audio: enAudio) == 4)
        // A full "en" track counts as English for the original language.
        #expect(index(enSubtitles, .smart, audio: japaneseAudio) == 3)
        #expect(index(enSubtitles, .always, preferring: "en", audio: englishAudio) == 3)
    }

    @Test
    func `case d: audio with no language gets forced subtitles only in Smart`() {
        let subtitles = [Stream(index: 3, language: "eng"), Stream(index: 4, language: "eng", isForced: true)]

        #expect(index(subtitles, .smart, audio: untaggedAudio) == 4)
        #expect(index([Stream(index: 3, language: "eng")], .smart, audio: untaggedAudio) == nil)
        #expect(index(subtitles, .smart, audio: nil) == 4)
    }

    @Test
    func `untagged audio named by its title is that language`() {
        let subtitles = [Stream(index: 3, language: "eng")]

        #expect(index(subtitles, .smart, audio: Stream(index: 1, language: "und", title: "Japanese")) == 3)
    }

    @Test
    func `the preferred language may be any spelling`() {
        let subtitles = [Stream(index: 3, language: "fre"), Stream(index: 4, language: "fra")]

        #expect(index(subtitles, .always, preferring: "fr", audio: englishAudio) == 3)
        #expect(index(subtitles, .always, preferring: "French", audio: englishAudio) == 3)
    }

    // MARK: - Always

    @Test
    func `Always takes the first full track in the preferred language, else Only forced`() {
        let full = [Stream(index: 3, language: "eng", isForced: true), Stream(index: 4, language: "eng")]
        let forcedOnly = [Stream(index: 3, language: "eng", isForced: true), Stream(index: 4, language: "fra")]

        #expect(index(full, .always, audio: englishAudio) == 4)
        #expect(index(forcedOnly, .always, audio: englishAudio) == 3)
        #expect(index([Stream(index: 4, language: "fra")], .always, audio: englishAudio) == nil)
    }

    @Test
    func `case h: SDH only in the title isn't recognised; the default flag, then the order decide`() {
        let sdhFirst = [Stream(index: 3, language: "eng", title: "English SDH"), Stream(index: 4, language: "eng", title: "English")]
        let plainDefault = [
            Stream(index: 3, language: "eng", title: "English SDH"),
            Stream(index: 4, language: "eng", title: "English", isDefault: true),
        ]

        #expect(index(sdhFirst, .always, audio: englishAudio) == 3)
        #expect(index(plainDefault, .always, audio: englishAudio) == 4)
    }

    // MARK: - Only forced

    @Test
    func `Only forced: preferred language, else no language, else nothing`() {
        let preferredAndUntagged = [Stream(index: 3, language: "und", isForced: true), Stream(index: 4, language: "eng", isForced: true)]
        let untaggedOnly = [Stream(index: 3, language: "zxx", isForced: true), Stream(index: 4, language: "eng")]
        let foreignForced = [Stream(index: 3, language: "fra", isForced: true), Stream(index: 4, language: "eng")]

        #expect(index(preferredAndUntagged, .onlyForced, audio: englishAudio) == 4)
        #expect(index(untaggedOnly, .onlyForced, audio: englishAudio) == 3)
        #expect(index(foreignForced, .onlyForced, audio: englishAudio) == nil)
    }

    @Test(arguments: ["und", "mul", "zxx", "unknown", ""])
    func `case d: a forced track with no language counts for Only forced`(tag: String) {
        #expect(index([Stream(index: 3, language: tag, isForced: true)], .onlyForced, audio: englishAudio) == 3)
    }

    @Test(arguments: SubtitleRuleMode.allCases)
    func `no subtitles, no choice`(mode: SubtitleRuleMode) {
        #expect(index([], mode, audio: japaneseAudio) == nil)
    }

    @Test
    func `modes are Jellyfin's raw values`() {
        #expect(SubtitleRuleMode(rawValue: "OnlyForced") == .onlyForced)
        #expect(SubtitleRuleMode(rawValue: "Smart") == .smart)
        #expect(SubtitleRuleMode(rawValue: "Default") == .default)
    }
}
