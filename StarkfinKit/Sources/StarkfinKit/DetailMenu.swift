//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One entry of the detail page's "•••" menu (spec 5.4, NER-981).
public enum DetailMenuEntry: Equatable, Sendable {
    /// The same as the Play button's long press: shown only when Play would resume.
    case playFromBeginning
    /// Upstream's `ShuffleButton`, as in the long-press menu on a poster.
    case shuffle
    case versions
    case mediaInfo
    case markSeasonWatched
    case goToSeries
}

public enum DetailMenu {

    /// The menu's entries, in display order. An empty result hides the "•••" button.
    /// - Parameters:
    ///   - versionCount: media sources of the item that will play.
    ///   - hasMediaSource: whether that item has a selected media source.
    ///   - hasSeason: a season is selected in the page's Episodes picker. On series and episode pages alike,
    ///     "Mark season watched" acts on that selected season (on an episode page it starts as the episode's
    ///     own season but follows the picker).
    ///   - hasSeries: the page's item belongs to a series.
    ///   - canPlayFromBeginning: the page's Play button would resume (it has a resume point).
    ///   - canShuffle: the page's item can be shuffled (`ShuffleButton`: a series, season, collection or folder).
    ///   - isFullProfile: the signed-in profile is Full. Media info is for Full profiles only, as in the
    ///     long-press menu on a poster (NER-891, NER-981).
    ///
    /// Every long-press option is reachable from the page (NER-981): Play from beginning and Shuffle are here,
    /// first; Play, Watched and Favourite are the page's own buttons.
    public static func entries(
        kind: HeroMetadata.Kind,
        versionCount: Int,
        hasMediaSource: Bool,
        hasSeason: Bool,
        hasSeries: Bool,
        canPlayFromBeginning: Bool,
        canShuffle: Bool,
        isFullProfile: Bool
    ) -> [DetailMenuEntry] {
        var entries: [DetailMenuEntry] = []

        if canPlayFromBeginning {
            entries.append(.playFromBeginning)
        }
        if canShuffle {
            entries.append(.shuffle)
        }
        if versionCount > 1 {
            entries.append(.versions)
        }
        // A series page plays different episodes, so "media info" would describe a file the page isn't about.
        if hasMediaSource, kind != .series, isFullProfile {
            entries.append(.mediaInfo)
        }
        if hasSeason, kind == .series || kind == .episode {
            entries.append(.markSeasonWatched)
        }
        if hasSeries, kind == .episode {
            entries.append(.goToSeries)
        }

        return entries
    }

    /// "Mark Season 2 Watched" / "Mark Specials Unwatched"; "Mark Season Watched" without a name.
    public static func seasonToggleTitle(seasonName: String?, isPlayed: Bool) -> String {
        let state = isPlayed ? "Unwatched" : "Watched"
        let name = seasonName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return name.isEmpty ? "Mark Season \(state)" : "Mark \(name) \(state)"
    }
}
