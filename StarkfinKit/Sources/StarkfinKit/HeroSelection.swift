//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Rules for which item the Home hero shows.
public enum HeroSelection {

    /// Focus must rest this long before the hero changes, so fast scrolling doesn't flicker (spec 2).
    public static let focusDebounce: Duration = .milliseconds(250)

    /// Before anything is focused: the first Continue Watching item, else the first item of the
    /// first non-empty Recently Added row (rows are in server library order).
    public static func defaultItemID(firstResumeID: String?, firstLatestIDs: [String?]) -> String? {
        firstResumeID ?? firstLatestIDs.lazy.compactMap(\.self).first
    }

    /// The row right below the hero: the first row (in Home order) that has items, as empty rows
    /// are hidden. Focus entering it scrolls Home back to the top.
    public static func firstRowID(_ rows: [(id: String, hasItems: Bool)]) -> String? {
        rows.first(where: \.hasItems)?.id
    }

    /// The hero's height as a fraction of the screen. Above a portrait poster row it is shorter, so
    /// the hero and that row (header, posters and 2-line titles, focused) fit on one 1080 pt screen
    /// with the top of the hero in place (see `restingOffset`). Landscape rows are shorter.
    public static func heightFraction(firstRowIsPortrait: Bool) -> Double {
        firstRowIsPortrait ? 0.38 : 0.55
    }

    /// Where Home comes to rest for a proposed vertical scroll offset (0 is the top, hero fully shown).
    ///
    /// tvOS focus scrolling keeps the focused row about 115 pt clear of the bottom edge, so the
    /// next row peeks in. At the top of Home the first row sits inside that margin (the hero fills
    /// the rest of the screen), so every focus move in it, along the row too, asks for a ~70-100 pt
    /// scroll that tucks the hero under the tab pill. A scroll that short, under half the shortest
    /// hero, only buys that margin: Home stays at the top. Reaching the second row takes several
    /// hundred points, so it still scrolls.
    public static func restingOffset(proposed: Double, viewportHeight: Double) -> Double {
        let topSnapLimit = viewportHeight * heightFraction(firstRowIsPortrait: true) / 2
        return proposed > 0 && proposed < topSnapLimit ? 0 : proposed
    }
}
