//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// A title the iOS Home hero could show: a Continue Watching item or a Recently Added one.
public struct HeroPickCandidate: Equatable, Sendable {

    public let id: String
    /// The show an episode or season belongs to; `nil` for anything else.
    public let seriesID: String?

    public init(id: String, seriesID: String? = nil) {
        self.id = id
        self.seriesID = seriesID
    }

    /// An episode and its show are the same title.
    var titleKey: String {
        seriesID ?? id
    }
}

/// Which titles the iOS Home hero swipes through (part 2 spec W4; plan ruling R4).
public enum HeroPicks {

    public static let limit = 6

    /// Continue Watching first, in its order; then the libraries take turns with their newest additions (each row is
    /// newest first, the rows in server library order). A title never shows twice.
    /// - Returns: the item ids, at most `limit`.
    public static func pick(
        resume: [HeroPickCandidate],
        latestByLibrary: [[HeroPickCandidate]],
        limit: Int = HeroPicks.limit
    ) -> [String] {
        guard limit > 0 else { return [] }

        var picks: [String] = []
        var seenTitles = Set<String>()

        /// Adds a title unless it's already in; true once the picks are full.
        func add(_ candidate: HeroPickCandidate) -> Bool {
            if seenTitles.insert(candidate.titleKey).inserted {
                picks.append(candidate.id)
            }
            return picks.count >= limit
        }

        for candidate in resume {
            if add(candidate) {
                return picks
            }
        }

        let longestRow = latestByLibrary.map(\.count).max() ?? 0
        for position in 0 ..< longestRow {
            for row in latestByLibrary where position < row.count {
                if add(row[position]) {
                    return picks
                }
            }
        }

        return picks
    }
}
