//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One entry of Jellyfin's `/Localization/Cultures`, as plain values, mapped by the app.
public struct LanguageMenuCulture: Equatable, Sendable {

    /// The name the menu shows for it (the app's own name for the language).
    public var name: String
    /// `TwoLetterISOLanguageName`, e.g. "de".
    public var twoLetter: String?
    /// `ThreeLetterISOLanguageName`, the code a setting stores: "deu" or "ger", depending on the server.
    public var threeLetter: String?
    /// `ThreeLetterISOLanguageNames`: every three-letter code for it, e.g. ["deu", "ger"].
    public var threeLetterNames: [String]

    public init(name: String, twoLetter: String?, threeLetter: String?, threeLetterNames: [String] = []) {
        self.name = name
        self.twoLetter = twoLetter
        self.threeLetter = threeLetter
        self.threeLetterNames = threeLetterNames
    }
}

/// One row of a language menu, between its None row and "More languages…".
public struct LanguageMenuRow: Equatable, Sendable {

    /// Its entry in the culture list, or nil for a stored code the server doesn't list.
    public var culture: Int?
    public var name: String

    public init(culture: Int?, name: String) {
        self.culture = culture
        self.name = name
    }
}

/// A language menu's rows and which one is the stored choice (nil: None).
public struct LanguageMenu: Equatable, Sendable {

    public var rows: [LanguageMenuRow]
    /// A position in `rows`; nil when nothing is stored.
    public var selectedRow: Int?

    public init(rows: [LanguageMenuRow], selectedRow: Int?) {
        self.rows = rows
        self.selectedRow = selectedRow
    }
}

/// Settings' language menus (owner, 16 Nov; fix round 1): the menu's "none" entry, English, the current
/// choice when it isn't on the list, the other twelve alphabetically, then "More languages…" with the
/// server's full list. Starkfin-other's `src/starkfin/rules/` uses the same table and gives the same order.
public enum LanguageMenuRules {

    /// Which of a culture's codes the setting stores.
    public enum Code: Sendable {
        case twoLetter
        case threeLetter
    }

    /// English, then the other twelve, matched by `TwoLetterISOLanguageName`. Never three-letter codes:
    /// servers lead with either the bibliographic ("ger") or the terminology ("deu") one.
    public static let shortListCodes = ["en", "af", "zh", "nl", "fr", "de", "hi", "it", "ja", "ko", "mi", "pt", "es"]

    /// The short list's names (owner ruling, fix round 1): fixed English, whatever the server or the
    /// Apple TV's language says.
    private static let englishNames: [String: String] = [
        "en": "English", "af": "Afrikaans", "zh": "Chinese", "nl": "Dutch", "fr": "French",
        "de": "German", "hi": "Hindi", "it": "Italian", "ja": "Japanese", "ko": "Korean",
        "mi": "Māori", "pt": "Portuguese", "es": "Spanish",
    ]

    /// A short-list language's fixed name, by two-letter code; nil for any other code.
    public static func englishName(_ twoLetter: String) -> String? {
        englishNames[twoLetter.lowercased()]
    }

    /// The name for a row off the short list: Māori keeps its macron when the name has lost it.
    public static func shownName(_ name: String) -> String {
        name == "Maori" ? "Māori" : name
    }

    /// The culture a stored code is for: the one whose own code it is, else (three-letter) the first that
    /// lists it among its other codes, so "deu" still finds German on a server that leads with "ger".
    public static func index(of current: String?, in cultures: [LanguageMenuCulture], code: Code) -> Int? {
        guard let current, !current.isEmpty else { return nil }

        switch code {
        case .twoLetter:
            return cultures.firstIndex { same($0.twoLetter, current) }
        case .threeLetter:
            return cultures.firstIndex { same($0.threeLetter, current) }
                ?? cultures.firstIndex { $0.threeLetterNames.contains { same($0, current) } }
        }
    }

    /// The menu for a culture list and the stored value. Short-list languages the server doesn't have are
    /// left out; an empty list gives an empty menu, as the app has nothing to offer offline.
    public static func menu(_ cultures: [LanguageMenuCulture], current: String?, code: Code) -> LanguageMenu {
        guard !cultures.isEmpty else { return LanguageMenu(rows: [], selectedRow: nil) }

        // The first entry for each short-list language.
        var byCode: [String: Int] = [:]
        for (index, culture) in cultures.enumerated() {
            guard let two = culture.twoLetter?.lowercased(), englishNames[two] != nil, byCode[two] == nil else { continue }

            byCode[two] = index
        }

        func row(_ code: String) -> LanguageMenuRow? {
            byCode[code].map { LanguageMenuRow(culture: $0, name: englishNames[code]!) }
        }

        let english = row("en").map { [$0] } ?? []
        let others = shortListCodes.dropFirst()
            .compactMap(row)
            .sorted { $0.name.compare($1.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending }
        var rows = english + others

        guard let current, !current.isEmpty else { return LanguageMenu(rows: rows, selectedRow: nil) }
        guard let currentIndex = index(of: current, in: cultures, code: code) else {
            // A code the server doesn't list: shown as itself, so it isn't hidden behind None.
            rows.insert(LanguageMenuRow(culture: nil, name: current), at: english.count)
            return LanguageMenu(rows: rows, selectedRow: english.count)
        }

        if let listed = rows.firstIndex(where: { $0.culture == currentIndex }) {
            return LanguageMenu(rows: rows, selectedRow: listed)
        }
        // Another entry for a listed language (it shares a three-letter code with it) selects that row.
        if code == .threeLetter, let listed = rows.firstIndex(where: { sameLanguage(cultures[$0.culture!], cultures[currentIndex]) }) {
            return LanguageMenu(rows: rows, selectedRow: listed)
        }

        rows.insert(LanguageMenuRow(culture: currentIndex, name: shownName(cultures[currentIndex].name)), at: english.count)
        return LanguageMenu(rows: rows, selectedRow: english.count)
    }

    private static func sameLanguage(_ lhs: LanguageMenuCulture, _ rhs: LanguageMenuCulture) -> Bool {
        let codes = Set((lhs.threeLetterNames + [lhs.threeLetter].compactMap(\.self)).map { $0.lowercased() })
        return (rhs.threeLetterNames + [rhs.threeLetter].compactMap(\.self)).contains { codes.contains($0.lowercased()) }
    }

    private static func same(_ code: String?, _ other: String) -> Bool {
        code?.caseInsensitiveCompare(other) == .orderedSame
    }
}
