//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The label under an episode or season card in Starkfin rows (Continue Watching, Next Up,
/// Recently Added): the show's name as the title, so kids can tell what it is, and
/// "S3:E10 · Magic" (episodes) or "Season 3" (seasons) below.
public struct EpisodeCardLabel: Equatable, Sendable {

    public var title: String
    public var subtitle: String?

    public init(title: String, subtitle: String?) {
        self.title = title
        self.subtitle = subtitle
    }

    /// `nil` without a show name, so the card keeps upstream's episode label.
    public static func label(
        seriesName: String?,
        seasonNumber: Int?,
        episodeNumber: Int?,
        episodeTitle: String?
    ) -> EpisodeCardLabel? {
        guard let series = nonBlank(seriesName) else { return nil }

        let parts = [
            HeroMetadataFormatter.episodeLocator(season: seasonNumber, episode: episodeNumber),
            nonBlank(episodeTitle),
        ].compactMap(\.self)

        return EpisodeCardLabel(
            title: series,
            subtitle: parts.isEmpty ? nil : parts.joined(separator: HeroMetadataFormatter.separator)
        )
    }

    /// A season card: "Angelina Ballerina" over "Season 3". `nil` without a show name, so the card
    /// keeps upstream's label (the season's own name).
    public static func season(seriesName: String?, seasonName: String?) -> EpisodeCardLabel? {
        guard let series = nonBlank(seriesName) else { return nil }

        return EpisodeCardLabel(title: series, subtitle: nonBlank(seasonName))
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }

        return trimmed
    }
}
