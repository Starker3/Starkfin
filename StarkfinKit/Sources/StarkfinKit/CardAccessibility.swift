//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What VoiceOver reads for a card on iOS (part 2 spec §4): its title, its kind and its progress, for example
/// "Bluey, Episode, Season 3, Episode 10, Magic, 40% watched".
public enum CardAccessibility {

    /// What a card shows, as VoiceOver names it.
    public enum Kind: Equatable, Sendable {
        case movie
        case series
        case season
        case episode
        case collection
        case person
        case video
        case other

        /// - Parameter itemType: a Jellyfin `BaseItemKind` raw value, e.g. "Movie".
        public init(itemType: String?) {
            switch itemType {
            case "Movie": self = .movie
            case "Series": self = .series
            case "Season": self = .season
            case "Episode": self = .episode
            case "BoxSet": self = .collection
            case "Person": self = .person
            case "Video", "MusicVideo": self = .video
            default: self = .other
            }
        }

        /// The word read after the title, or `nil` for none. A series is a "TV show", as on Search's badge.
        public var spokenName: String? {
            switch self {
            case .movie: "Movie"
            case .series: "TV show"
            case .season: "Season"
            case .episode: "Episode"
            case .collection: "Collection"
            case .person: "Person"
            case .video: "Video"
            case .other: nil
            }
        }
    }

    /// "Season 3, Episode 10, Magic", leaving out what's missing; `nil` when nothing is known.
    public static func episodeDetail(seasonNumber: Int?, episodeNumber: Int?, episodeTitle: String?) -> String? {
        var parts: [String] = []

        if let seasonNumber {
            parts.append("Season \(seasonNumber)")
        }
        if let episodeNumber {
            parts.append("Episode \(episodeNumber)")
        }
        if let title = episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            parts.append(title)
        }

        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "Watched", "40% watched", or `nil` before anything is watched. A started title never reads 0% or 100%.
    public static func progress(playedPercentage: Double?, isPlayed: Bool) -> String? {
        if isPlayed {
            return "Watched"
        }
        guard let playedPercentage, playedPercentage > 0 else { return nil }

        let whole = min(max(Int(playedPercentage.rounded()), 1), 99)
        return "\(whole)% watched"
    }

    /// The card's whole label: title, kind, detail and progress, each only when there is one. A season's own name
    /// ("Season 3", "Specials") stands in for the word "Season".
    public static func label(
        title: String,
        kind: Kind,
        detail: String?,
        playedPercentage: Double?,
        isPlayed: Bool
    ) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var parts: [String] = []

        if !title.isEmpty {
            parts.append(title)
        }
        if let name = kind.spokenName, !(kind == .season && !detail.isEmpty) {
            parts.append(name)
        }
        if !detail.isEmpty {
            parts.append(detail)
        }
        if let progress = progress(playedPercentage: playedPercentage, isPlayed: isPlayed) {
            parts.append(progress)
        }

        return parts.joined(separator: ", ")
    }
}
