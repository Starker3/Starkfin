//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// The Browse sort menu (spec 5.3). Raw values are Jellyfin `ItemSortBy` raw values.
public enum BrowseSort: String, CaseIterable, Identifiable, Sendable {

    case name = "SortName"
    case dateAdded = "DateCreated"
    case releaseDate = "PremiereDate"
    case rating = "CommunityRating"
    case random = "Random"

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .name: "Name"
        case .dateAdded: "Date Added"
        case .releaseDate: "Release Date"
        case .rating: "Rating"
        case .random: "Random"
        }
    }

    /// Newest and best-rated first; names A to Z.
    public var defaultDescending: Bool {
        switch self {
        case .dateAdded, .releaseDate, .rating: true
        case .name, .random: false
        }
    }

    public var supportsDirection: Bool {
        self != .random
    }

    /// Maps the library's current sort key back to a menu option. `nil` for sorts not in the menu.
    public init?(sortKey: String?) {
        guard let sortKey else { return nil }

        if sortKey == "Name" {
            self = .name
            return
        }

        self.init(rawValue: sortKey)
    }
}

/// Labels for the Browse filter bar chips.
public enum FilterBarText {

    public static func genres(_ selected: [String]) -> String {
        guard let first = selected.first else { return "Genres" }

        return selected.count == 1 ? first : "\(first) +\(selected.count - 1)"
    }

    public static func sort(_ sort: BrowseSort, descending: Bool) -> String {
        guard sort.supportsDirection else { return sort.title }

        return "\(sort.title) \(descending ? "↓" : "↑")"
    }
}
