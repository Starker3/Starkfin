//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The player overlay's title line, just above the progress bar (spec 5.5): the title, larger,
/// then the secondary part on the same line, which truncates first.
public struct PlayerTitle: Equatable, Sendable {

    public var title: String
    /// The episode part, e.g. "S2:E3 · The Long Night", or a movie's year.
    public var subtitle: String?

    public init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }
}

public enum PlayerTitleFormatter {

    /// Episodes: the series name, then "S2:E3 · Episode title". Movies: the name, then the year.
    /// Everything else: the item's name alone.
    public static func title(
        kind: HeroMetadata.Kind,
        name: String?,
        seriesName: String?,
        seasonNumber: Int?,
        episodeNumber: Int?,
        year: Int? = nil
    ) -> PlayerTitle {
        let name = nonBlank(name)

        guard kind == .episode else {
            guard let name else { return PlayerTitle(title: "") }

            let year = kind == .movie ? year.flatMap { $0 > 0 ? String($0) : nil } : nil
            return PlayerTitle(title: name, subtitle: year)
        }

        let locator = HeroMetadataFormatter.episodeLocator(season: seasonNumber, episode: episodeNumber)

        guard let series = nonBlank(seriesName) else {
            // No series name: the episode title leads and the locator becomes the secondary part.
            return PlayerTitle(title: name ?? locator ?? "", subtitle: name == nil ? nil : locator)
        }

        let parts = [locator, name].compactMap(\.self)
        return PlayerTitle(
            title: series,
            subtitle: parts.isEmpty ? nil : parts.joined(separator: HeroMetadataFormatter.separator)
        )
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }

        return trimmed
    }
}
