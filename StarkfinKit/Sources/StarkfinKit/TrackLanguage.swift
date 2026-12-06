//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Starkfin's one language normaliser, for tracks, the account's preferences and the show memory alike (track
/// selection spec, rule 2). Jellyfin compares raw tags, so an "en" track never counts as English there; Starkfin
/// normalises both sides first. There is no match by prefix or by loose title: only a region is cut ("pt-BR" is
/// "pt"), and a title stands in for a missing language only as a whole language name.
public enum TrackLanguage {

    /// Tags that name no language: Jellyfin's `IsLanguageUndefined` list (MediaStreamSelector, v12.4).
    static let undetermined: Set<String> = ["und", "unknown", "undetermined", "mul", "zxx"]

    /// ISO 639-2 bibliographic codes and their terminology codes. Foundation canonicalises some of these and not
    /// others ("ger" is, "mao" isn't), so the table decides.
    static let bibliographic: [String: String] = [
        "alb": "sqi", "arm": "hye", "baq": "eus", "bur": "mya", "chi": "zho", "cze": "ces", "dut": "nld",
        "fre": "fra", "geo": "kat", "ger": "deu", "gre": "ell", "ice": "isl", "mac": "mkd", "mao": "mri",
        "may": "msa", "per": "fas", "rum": "ron", "slo": "slk", "tib": "bod", "wel": "cym",
    ]

    /// Words a title may carry after the language's name and still name only the language ("English SDH").
    static let titleQualifiers: Set<String> = ["sdh", "cc", "forced", "full"]

    /// Every language's English name, as lower-case words without accents ("maori", "norwegian bokmal"), to its code.
    static let names: [String: String] = {
        let english = Locale(identifier: "en")
        var names: [String: String] = [:]

        for language in Locale.LanguageCode.isoLanguageCodes {
            guard let name = english.localizedString(forLanguageCode: language.identifier),
                  let code = code(language.identifier)
            else { continue }

            let key = words(name).joined(separator: " ")
            if !key.isEmpty, names[key] == nil {
                names[key] = code
            }
        }

        return names
    }()

    /// The ISO 639-2/T code for a language tag or name, or `nil` when it names no language.
    /// "en", "eng" and "English" are "eng"; "ger", "deu" and "de" are "deu"; "pt-BR" is "por"; "und", "" and `nil`
    /// are `nil`. A tag of 4 or more letters must be a whole language name ("engl" is `nil`).
    public static func code(_ tag: String?) -> String? {
        guard let trimmed = tag?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !trimmed.isEmpty else {
            return nil
        }

        let base = String(trimmed.prefix { $0 != "-" && $0 != "_" })
        guard !undetermined.contains(base), base.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }

        if let terminology = bibliographic[base] {
            return terminology
        }

        switch base.count {
        case 2:
            return Locale.LanguageCode(base).identifier(.alpha3) ?? base
        case 3:
            return base
        default:
            return base == trimmed ? names[words(trimmed).joined(separator: " ")] : nil
        }
    }

    /// A track's language: its tag, else (only when the tag names no language) its title, when the title is a
    /// language's English name as a whole, optionally followed by SDH, CC, Forced or Full: "English" and
    /// "English (SDH)" are English; "Commentary for English learners" and "English Commentary" are not.
    public static func code(tag: String?, title: String?) -> String? {
        if let code = code(tag) {
            return code
        }

        guard let title else { return nil }

        let titleWords = words(title)
        for length in stride(from: min(3, titleWords.count), through: 1, by: -1) {
            guard let code = names[titleWords[0 ..< length].joined(separator: " ")] else { continue }

            return titleWords[length...].allSatisfy(titleQualifiers.contains) ? code : nil
        }

        return nil
    }

    /// Lower-case words without accents, split at anything that isn't a letter.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .lowercased()
            .split { !$0.isLetter }
            .map(String.init)
    }
}
