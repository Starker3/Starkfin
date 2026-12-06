//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The user-data fields that can move an item into, out of or within a row: Continue Watching, Next Up, Favorites, and
/// a detail page's Play target.
public struct RowUserData: Equatable, Sendable {

    public var isPlayed: Bool?
    public var playbackPositionTicks: Int?
    public var playCount: Int?
    public var lastPlayedDate: Date?
    public var isFavorite: Bool?
    public var likes: Bool?

    public init(
        isPlayed: Bool?,
        playbackPositionTicks: Int?,
        playCount: Int?,
        lastPlayedDate: Date?,
        isFavorite: Bool?,
        likes: Bool?
    ) {
        self.isPlayed = isPlayed
        self.playbackPositionTicks = playbackPositionTicks
        self.playCount = playCount
        self.lastPlayedDate = lastPlayedDate
        self.isFavorite = isFavorite
        self.likes = likes
    }
}

/// What made a row refresh for a store change.
public enum RowRefreshTrigger: Equatable, Sendable {
    case userDataChanged
    case libraryChanged
    case itemDeleted
}

/// Home rows loaded two or three times at sign-in (NER-795): every fetch that stored an item's user data again, from
/// another endpoint or another row, counted as a change, and Continue Watching and Next Up fetched again 0.35 s later,
/// then again 5 s after that.
public enum HomeRowRefreshRules {

    /// Store changes in a burst are gathered this long before a row refreshes.
    public static let coalescingDelay: TimeInterval = 0.35
    /// A row's automatic refreshes, its own load included, are at least this far apart.
    public static let minimumSpacing: TimeInterval = 5

    /// Only the fields that can move a row count (`RowUserData`); identifiers, rounding and counts that differ between
    /// endpoints don't.
    public static func changesRows(_ old: RowUserData?, _ new: RowUserData?) -> Bool {
        old != new
    }

    /// How long a row waits before refreshing for a store change, `secondsSinceLastLoad` after its last load or
    /// refresh (`nil`: none yet). A burst during sign-in becomes at most one refresh, 5 s after the row's own load.
    public static func storeRefreshDelay(secondsSinceLastLoad: TimeInterval?) -> TimeInterval {
        guard let secondsSinceLastLoad else { return coalescingDelay }

        // A clock moved back: as if it had just loaded.
        let elapsed = max(0, secondsSinceLastLoad)
        return max(coalescingDelay, minimumSpacing - elapsed)
    }

    /// The debug log line for a row's refresh: the trigger and the row's name, never an id or a sign-in.
    public static func debugLine(trigger: RowRefreshTrigger, row: String) -> String {
        let reason = switch trigger {
        case .userDataChanged: "after a user-data change"
        case .libraryChanged: "after a library change"
        case .itemDeleted: "after an item was deleted"
        }

        return "Row refresh: \(row), \(reason)"
    }
}
