//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A profile's recent searches on one device (NER-1060): newest first, the last `limit`, with no repeats. A search
/// counts as a repeat of another when they match ignoring case and surrounding spaces. The app saves one only when a
/// result is opened from it, so half-typed text never gets here.
public struct SearchHistory: Codable, Equatable, Sendable {

    /// How many searches are kept.
    public static let limit = 10

    /// Newest first, trimmed, as last typed.
    public private(set) var entries: [String]

    public init(entries: [String] = []) {
        var history = SearchHistory(unchecked: [])
        for entry in entries.reversed() {
            history = history.adding(entry)
        }
        self = history
    }

    private init(unchecked entries: [String]) {
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey {
        case entries
    }

    /// A stored history is read back through `init(entries:)`, so a long, repeating or blank-holding one is tidied
    /// as it's read.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(entries: container.decodeIfPresent([String].self, forKey: .entries) ?? [])
    }

    public var isEmpty: Bool {
        entries.isEmpty
    }

    /// `query` at the top. A repeat of an entry replaces it (moves it up, with the new spelling). Nothing for a blank
    /// query. The oldest entries beyond `limit` fall off.
    public func adding(_ query: String) -> SearchHistory {
        guard let query = Self.normalized(query) else { return self }

        let key = Self.key(query)
        var entries = self.entries.filter { Self.key($0) != key }
        entries.insert(query, at: 0)

        return SearchHistory(unchecked: Array(entries.prefix(Self.limit)))
    }

    /// Without `query` (matched ignoring case and surrounding spaces).
    public func removing(_ query: String) -> SearchHistory {
        guard let query = Self.normalized(query) else { return self }

        let key = Self.key(query)
        return SearchHistory(unchecked: entries.filter { Self.key($0) != key })
    }

    public func cleared() -> SearchHistory {
        SearchHistory()
    }

    /// The `UserDefaults`-style field name the history is stored under. The history belongs to the signed-in
    /// profile (its Jellyfin user), so each profile on a device, kids' and restricted ones included, has its own.
    public static let storageField = "starkfinSearchHistory"

    private static func normalized(_ query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func key(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive], locale: nil)
    }
}
