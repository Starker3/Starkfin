//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// The Play / Resume pill's title (spec 5.4).
public enum PlayButtonLabel {

    /// - Parameters:
    ///   - pageKind: the kind of page the pill is on. Only series pages name the episode.
    ///   - seasonNumber, episodeNumber: of the item that will play (the next-up episode on a series page).
    ///   - playbackPositionTicks: that item's resume position.
    /// - Returns: "Play", "Resume", or on a series page "Play S1:E1" / "Resume S2:E3".
    public static func title(
        pageKind: HeroMetadata.Kind,
        seasonNumber: Int?,
        episodeNumber: Int?,
        playbackPositionTicks: Int?
    ) -> String {
        let verb = (playbackPositionTicks ?? 0) > 0 ? "Resume" : "Play"

        guard pageKind == .series,
              let locator = HeroMetadataFormatter.episodeLocator(season: seasonNumber, episode: episodeNumber)
        else { return verb }

        return "\(verb) \(locator)"
    }
}
