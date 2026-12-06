//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

/// Settings' language menus: a short list, then "More languages…" (owner, 16 Nov; fix round 1).
struct LanguageMenuRulesTests {

    private func culture(_ name: String, _ two: String?, _ three: String?, _ threes: [String] = []) -> LanguageMenuCulture {
        LanguageMenuCulture(
            name: name,
            twoLetter: two,
            threeLetter: three,
            threeLetterNames: threes.isEmpty ? [three].compactMap(\.self) : threes
        )
    }

    /// Shaped like `/Localization/Cultures`, shuffled: some entries lead with the bibliographic code ("ger",
    /// "fre", "mao"), some with the terminology code ("nld", "zho", "spa"); the server's names aren't the
    /// menu's ("Dutch; Flemish", "Maori"); Welsh, Abkhazian and Swedish aren't on the short list.
    private var fixture: [LanguageMenuCulture] {
        [
            culture("Abkhazian", "ab", "abk"),
            culture("Spanish; Castilian", "es", "spa"),
            culture("German", "de", "ger", ["ger", "deu"]),
            culture("Welsh", "cy", "wel", ["wel", "cym"]),
            culture("Maori", "mi", "mao", ["mao", "mri"]),
            culture("English", "en", "eng"),
            culture("French", "fr", "fre", ["fre", "fra"]),
            culture("Afrikaans", "af", "afr"),
            culture("Dutch; Flemish", "nl", "nld", ["nld", "dut"]),
            culture("Chinese", "zh", "zho", ["zho", "chi"]),
            culture("Hindi", "hi", "hin"),
            culture("Italian", "it", "ita"),
            culture("Japanese", "ja", "jpn"),
            culture("Korean", "ko", "kor"),
            culture("Portuguese", "pt", "por"),
            culture("Swedish", "sv", "swe"),
        ]
    }

    private let shortListNames = [
        "English",
        "Afrikaans", "Chinese", "Dutch", "French", "German", "Hindi",
        "Italian", "Japanese", "Korean", "Māori", "Portuguese", "Spanish",
    ]

    private func menu(
        _ cultures: [LanguageMenuCulture]? = nil,
        current: String? = nil,
        code: LanguageMenuRules.Code = .threeLetter
    ) -> LanguageMenu {
        LanguageMenuRules.menu(cultures ?? fixture, current: current, code: code)
    }

    private func names(_ menu: LanguageMenu) -> [String] {
        menu.rows.map(\.name)
    }

    /// The selected row's name, or nil for None.
    private func selected(_ menu: LanguageMenu) -> String? {
        menu.selectedRow.map { menu.rows[$0].name }
    }

    // MARK: Order and names

    @Test
    func `English first, then the twelve alphabetically, with fixed names`() {
        #expect(names(menu()) == shortListNames)
    }

    @Test
    func `rows point at their server entry`() {
        #expect(menu().rows.map(\.culture) == [5, 7, 9, 8, 6, 2, 10, 11, 12, 13, 4, 14, 1])
    }

    @Test
    func `the short list is the same whatever order the server sends`() {
        #expect(names(menu(Array(fixture.reversed()))) == shortListNames)
    }

    @Test
    func `short-list names don't follow the server's or the device's names`() {
        // A French Apple TV or another server spelling changes nothing: the names (and so the order) are fixed.
        var cultures = fixture
        cultures[2] = culture("Allemand", "de", "ger", ["ger", "deu"])
        cultures[4] = culture("Māori", "mi", "mao", ["mao", "mri"])
        cultures[9] = culture("Zhongwen", "zh", "zho", ["zho", "chi"])

        #expect(names(menu(cultures)) == shortListNames)
    }

    @Test
    func `the fixed names table`() {
        #expect(LanguageMenuRules.shortListCodes == ["en", "af", "zh", "nl", "fr", "de", "hi", "it", "ja", "ko", "mi", "pt", "es"])
        #expect(LanguageMenuRules.shortListCodes.compactMap { LanguageMenuRules.englishName($0) } == [
            "English", "Afrikaans", "Chinese", "Dutch", "French", "German", "Hindi",
            "Italian", "Japanese", "Korean", "Māori", "Portuguese", "Spanish",
        ])
        #expect(LanguageMenuRules.englishName("DE") == "German")
        #expect(LanguageMenuRules.englishName("sv") == nil)
    }

    // MARK: Matching

    @Test
    func `languages the server doesn't have are left out`() {
        let cultures = fixture.filter { $0.twoLetter != "hi" && $0.twoLetter != "mi" }

        #expect(names(menu(cultures)) == shortListNames.filter { $0 != "Hindi" && $0 != "Māori" })
    }

    @Test
    func `regional entries don't stand in for a language`() {
        // The live server lists "zh-hk", "pt-br" and "es-419" next to "zh", "pt" and "es".
        let cultures = [
            culture("Chinese (Hong Kong)", "zh-hk", "zho", ["zho", "chi"]),
            culture("Portuguese (Brazil)", "pt-br", "por"),
        ]

        #expect(menu(cultures).rows.isEmpty)
    }

    @Test
    func `a language listed twice by the server shows once, from its first entry`() {
        let cultures = fixture + [culture("German (again)", "de", "deu")]
        let menu = menu(cultures)

        #expect(names(menu) == shortListNames)
        #expect(menu.rows[5].culture == 2)
    }

    @Test
    func `two-letter codes match whatever their case`() {
        #expect(names(menu([culture("English", "EN", "eng"), culture("French", "Fr", "fre")])) == ["English", "French"])
    }

    @Test
    func `no culture list gives an empty menu, even with a stored choice`() {
        #expect(menu([], current: "eng") == LanguageMenu(rows: [], selectedRow: nil))
    }

    // MARK: The current choice

    @Test
    func `nothing stored selects None`() {
        #expect(menu(current: nil).selectedRow == nil)
        #expect(menu(current: "").selectedRow == nil)
        #expect(names(menu(current: "")) == shortListNames)
    }

    @Test
    func `a current choice on the list is selected, not added`() {
        // Stored with either code: "deu" when the server leads with "ger"; "mri" when it leads with "mao".
        for (current, name) in [("ger", "German"), ("deu", "German"), ("ENG", "English"), ("mri", "Māori"), ("spa", "Spanish")] {
            let menu = menu(current: current)

            #expect(names(menu) == shortListNames)
            #expect(selected(menu) == name)
        }
    }

    @Test
    func `a current choice off the list goes just after English, selected`() {
        let menu = menu(current: "wel")
        var expected = shortListNames
        expected.insert("Welsh", at: 1)

        #expect(names(menu) == expected)
        #expect(menu.selectedRow == 1)
        #expect(menu.rows[1].culture == 3)
    }

    @Test
    func `a current choice off the list matches by any of its three-letter codes`() {
        #expect(selected(menu(current: "CYM")) == "Welsh")
    }

    @Test
    func `a current choice off the list keeps Māori's macron`() {
        let cultures = fixture.filter { $0.twoLetter != "mi" } + [culture("Maori", "mi-x", "mao", ["mao", "mri"])]

        #expect(selected(menu(cultures, current: "mao")) == "Māori")
    }

    @Test
    func `a current choice off the list goes first when the server has no English`() {
        let menu = menu(fixture.filter { $0.twoLetter != "en" }, current: "swe")

        #expect(names(menu).prefix(2) == ["Swedish", "Afrikaans"])
        #expect(menu.selectedRow == 0)
    }

    @Test
    func `a second entry for the same language selects the listed row`() {
        // "deu" is the second entry's own code, and one of the first (listed) entry's codes: same language.
        let cultures = fixture + [culture("German (again)", "de", "deu")]
        let menu = menu(cultures, current: "deu")

        #expect(names(menu) == shortListNames)
        #expect(selected(menu) == "German")
        #expect(menu.selectedRow.map { menu.rows[$0].culture } == 2)
    }

    @Test
    func `a second entry with a short-list code but its own language is added and selected`() {
        // Review I1: "yue" shares "zh" with Chinese but none of its three-letter codes.
        let cultures = fixture + [culture("Cantonese", "zh", "yue")]
        let menu = menu(cultures, current: "yue")
        var expected = shortListNames
        expected.insert("Cantonese", at: 1)

        #expect(names(menu) == expected)
        #expect(menu.selectedRow == 1)
        #expect(menu.rows[1].culture == cultures.count - 1)
    }

    @Test
    func `a stored code the server doesn't know is shown as itself, selected`() {
        let menu = menu(current: "xyz")
        var expected = shortListNames
        expected.insert("xyz", at: 1)

        #expect(names(menu) == expected)
        #expect(menu.selectedRow == 1)
        #expect(menu.rows[1].culture == nil)
    }

    @Test
    func `a two-letter setting matches the current choice by its two-letter code`() {
        #expect(selected(menu(current: "sv", code: .twoLetter)) == "Swedish")
        #expect(selected(menu(current: "de", code: .twoLetter)) == "German")
        #expect(names(menu(current: "de", code: .twoLetter)) == shortListNames)
    }

    @Test
    func `the current culture is found by its stored code`() {
        #expect(LanguageMenuRules.index(of: "ger", in: fixture, code: .threeLetter) == 2)
        #expect(LanguageMenuRules.index(of: "deu", in: fixture, code: .threeLetter) == 2)
        #expect(LanguageMenuRules.index(of: "FRA", in: fixture, code: .threeLetter) == 6)
        #expect(LanguageMenuRules.index(of: "de", in: fixture, code: .threeLetter) == nil)
        #expect(LanguageMenuRules.index(of: "de", in: fixture, code: .twoLetter) == 2)
        #expect(LanguageMenuRules.index(of: nil, in: fixture, code: .threeLetter) == nil)
        #expect(LanguageMenuRules.index(of: "", in: fixture, code: .threeLetter) == nil)
    }

    @Test
    func `the stored code's own culture wins over one that only lists it as another code`() {
        let cultures = [culture("German (old)", "de", "ger", ["ger", "deu"]), culture("German", "de", "deu")]

        #expect(LanguageMenuRules.index(of: "deu", in: cultures, code: .threeLetter) == 1)
    }

    // MARK: Names

    @Test
    func `Maori is shown with its macron`() {
        #expect(LanguageMenuRules.shownName("Maori") == "Māori")
        #expect(LanguageMenuRules.shownName("Māori") == "Māori")
        #expect(LanguageMenuRules.shownName("German") == "German")
    }
}
