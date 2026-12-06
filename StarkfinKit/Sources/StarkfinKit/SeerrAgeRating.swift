//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Age ratings for Seerr titles (NER-879), so a profile with a Max parental rating in Jellyfin sees only
/// Seerr titles its library would show.
///
/// Seerr's search results carry no rating; a title's details do (`releases` for movies, `contentRatings`
/// for series). The scores copy Jellyfin's own AU and US tables (`Emby.Server.Implementations/Localization/
/// Ratings/{au,us}.json`), the scale `UserPolicy.maxParentalRating` uses. The server's
/// `/Localization/ParentalRatings` only lists its own country's table, so it can't score these.
public enum SeerrAgeRating {

    /// Countries tried in order: the household's, then the one most titles have.
    public static let countries = ["AU", "US"]

    /// Titles looked up per search; the rest of the page isn't shown to a profile with a limit.
    public static let maxLookups = 20
    /// Detail lookups in flight at once (A10X, and each response is up to ~90 KB).
    public static let maxConcurrentLookups = 6

    /// The score for a label in a country, or `nil` when it isn't in Jellyfin's table.
    public static func score(_ label: String, country: String) -> Int? {
        tables[country.uppercased()]?[normalized(label)]
    }

    /// A title's score: the strictest of its first rated country's labels, or `nil` when no country in
    /// `countries` has a label Jellyfin knows.
    public static func score(for details: SeerrMediaDetails) -> Int? {
        for country in countries {
            let scores = labels(in: details, country: country).compactMap { score($0, country: country) }

            if let strictest = scores.max() {
                return strictest
            }
        }

        return nil
    }

    /// No limit shows everything. With one, a title shows only when it has a score at or under it.
    public static func allows(score: Int?, limit: Int?) -> Bool {
        guard let limit else { return true }
        guard let score else { return false }

        return score <= limit
    }

    // MARK: - Private

    private static func labels(in details: SeerrMediaDetails, country: String) -> [String] {
        let movieLabels = (details.releases?.results ?? [])
            .filter { $0.country?.uppercased() == country }
            .flatMap { $0.releaseDates ?? [] }
            .compactMap(\.certification)

        let seriesLabels = (details.contentRatings?.results ?? [])
            .filter { $0.country?.uppercased() == country }
            .compactMap(\.rating)

        return movieLabels + seriesLabels
    }

    /// Upper case without spaces, so "R 18+", "R18+" and "r18+" match.
    private static func normalized(_ label: String) -> String {
        label.uppercased().filter { !$0.isWhitespace }
    }

    private static let tables: [String: [String: Int]] = [
        "AU": table([
            (["Exempt", "G"], 0),
            (["7+"], 7),
            (["PG"], 15),
            (["M"], 15),
            (["MA", "MA 15+", "MA15+"], 15),
            (["16+"], 16),
            (["18+", "R", "R18+", "R 18+"], 18),
            (["X", "X18", "X 18", "X18+", "X 18+"], 1000),
            (["RC"], 1001),
        ]),
        "US": table([
            (["Approved", "G", "TV-G", "TV-Y"], 0),
            (["TV-Y7", "TV-Y7-FV"], 7),
            (["PG", "TV-PG"] + suffixed("TV-PG", "D", "L", "S", "V"), 10),
            (["PG-13"], 13),
            (["TV-14"] + suffixed("TV-14", "D", "L", "S", "V"), 14),
            (["R"], 17),
            (["NC-17", "TV-MA"] + suffixed("TV-MA", "L", "S", "V"), 17),
            (["TV-X", "TV-AO"], 18),
        ]),
    ]

    private static func table(_ rows: [([String], Int)]) -> [String: Int] {
        var table: [String: Int] = [:]
        for (labels, score) in rows {
            for label in labels {
                table[normalized(label)] = score
            }
        }
        return table
    }

    /// Jellyfin's US table lists every combination of content descriptors in this order, e.g. "TV-PG-DLS".
    private static func suffixed(_ base: String, _ descriptors: String...) -> [String] {
        var combinations: [String] = [""]
        for descriptor in descriptors {
            combinations += combinations.map { $0 + descriptor }
        }
        return combinations.filter { !$0.isEmpty }.map { "\(base)-\($0)" }
    }
}
