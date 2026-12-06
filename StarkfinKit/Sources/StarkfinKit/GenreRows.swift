//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

public struct GenreCount: Equatable, Sendable {

    public let name: String
    public let itemCount: Int

    public init(name: String, itemCount: Int) {
        self.name = name
        self.itemCount = itemCount
    }
}

/// Picks the For You genre rows: the library's most-populated genres (spec 5.3).
public enum GenreRows {

    public static let maximumRows = 3

    /// Highest count first, ties by name (case-insensitive); empty genres and blank names are skipped.
    public static func top(_ genres: [GenreCount], limit: Int = maximumRows) -> [String] {
        genres
            .filter { $0.itemCount > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { lhs, rhs in
                if lhs.itemCount != rhs.itemCount {
                    return lhs.itemCount > rhs.itemCount
                }

                let left = lhs.name.lowercased()
                let right = rhs.name.lowercased()
                return left != right ? left < right : lhs.name < rhs.name
            }
            .prefix(max(limit, 0))
            .map(\.name)
    }
}
