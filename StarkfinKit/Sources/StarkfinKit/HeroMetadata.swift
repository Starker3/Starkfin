//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The values the hero's one-line details are built from, mapped from a Jellyfin item by the app.
public struct HeroMetadata: Equatable, Sendable {

    public enum Kind: Equatable, Sendable {
        case movie
        case series
        case episode
        case other
    }

    public var kind: Kind
    public var year: Int?
    /// Jellyfin ticks (10,000,000 per second).
    public var runtimeTicks: Int?
    public var seasonCount: Int?
    public var officialRating: String?
    public var communityRating: Double?
    /// Percentage, e.g. 56 for 56%.
    public var criticRating: Double?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var episodeTitle: String?
    /// "Ends at …" text from `EndsAtFormatter`. Shown last; never shown for series.
    public var endsAt: String?

    public init(
        kind: Kind = .other,
        year: Int? = nil,
        runtimeTicks: Int? = nil,
        seasonCount: Int? = nil,
        officialRating: String? = nil,
        communityRating: Double? = nil,
        criticRating: Double? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        endsAt: String? = nil
    ) {
        self.kind = kind
        self.year = year
        self.runtimeTicks = runtimeTicks
        self.seasonCount = seasonCount
        self.officialRating = officialRating
        self.communityRating = communityRating
        self.criticRating = criticRating
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.episodeTitle = episodeTitle
        self.endsAt = endsAt
    }
}

/// Builds "2010 · 1h 58m · PG-13 · ★ 7.3 · 56%" (movies), "2008 · 5 Seasons · TV-MA · ★ 9.5" (series)
/// and "S2:E3 · Title · 45m · TV-14 · ★ 8.1" (episodes). Missing parts are omitted.
public enum HeroMetadataFormatter {

    public static let separator = " · "

    private static let ticksPerMinute: Double = 600_000_000

    public static func line(for metadata: HeroMetadata) -> String {
        parts(for: metadata).joined(separator: separator)
    }

    public static func parts(for metadata: HeroMetadata) -> [String] {
        var parts: [String] = []

        switch metadata.kind {
        case .episode:
            if let locator = episodeLocator(season: metadata.seasonNumber, episode: metadata.episodeNumber) {
                parts.append(locator)
            }
            if let title = nonBlank(metadata.episodeTitle) {
                parts.append(title)
            }
            if let runtime = runtime(ticks: metadata.runtimeTicks) {
                parts.append(runtime)
            }

        case .series:
            if let year = year(metadata.year) {
                parts.append(year)
            }
            if let seasons = seasons(metadata.seasonCount) {
                parts.append(seasons)
            }

        case .movie, .other:
            if let year = year(metadata.year) {
                parts.append(year)
            }
            if let runtime = runtime(ticks: metadata.runtimeTicks) {
                parts.append(runtime)
            }
        }

        if let rating = nonBlank(metadata.officialRating) {
            parts.append(rating)
        }
        if let community = metadata.communityRating, community > 0 {
            parts.append(String(format: "★ %.1f", community))
        }
        if let critic = metadata.criticRating, critic > 0 {
            parts.append("\(Int(critic.rounded()))%")
        }
        if metadata.kind != .series, let endsAt = nonBlank(metadata.endsAt) {
            parts.append(endsAt)
        }

        return parts
    }

    public static func runtime(ticks: Int?) -> String? {
        guard let ticks, ticks > 0 else { return nil }

        let minutes = Int((Double(ticks) / ticksPerMinute).rounded())
        guard minutes > 0 else { return nil }

        let hours = minutes / 60
        let remainder = minutes % 60

        if hours == 0 {
            return "\(remainder)m"
        }
        if remainder == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(remainder)m"
    }

    public static func seasons(_ count: Int?) -> String? {
        guard let count, count > 0 else { return nil }

        return count == 1 ? "1 Season" : "\(count) Seasons"
    }

    static func episodeLocator(season: Int?, episode: Int?) -> String? {
        guard let season, let episode else { return nil }

        return "S\(season):E\(episode)"
    }

    private static func year(_ year: Int?) -> String? {
        guard let year, year > 0 else { return nil }

        return String(year)
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }

        return trimmed
    }
}
