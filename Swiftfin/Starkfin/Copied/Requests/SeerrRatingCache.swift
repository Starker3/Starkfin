//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Requests/SeerrRatingCache.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit

/// Seerr titles' age scores (`SeerrAgeRating`), looked up from their details and kept for the app's
/// lifetime, so editing a search doesn't fetch them again. A failed lookup isn't kept: it's tried again
/// on the next search, and the title stays hidden until then.
@MainActor
final class SeerrRatingCache {

    static let shared = SeerrRatingCache()

    /// By `rowID`. A `nil` score means the title has no rating Jellyfin knows.
    private var scores: [String: Int?] = [:]

    /// The titles from `titles` a profile with `limit` may see, in order. Looks up at most
    /// `SeerrAgeRating.maxLookups` titles, `SeerrAgeRating.maxConcurrentLookups` at a time.
    func allowed(_ titles: [SeerrSearchResult], limit: Int, client: SeerrClient) async -> [SeerrSearchResult] {
        let candidates = Array(titles.prefix(SeerrAgeRating.maxLookups))
        let missing = candidates.filter { scores[$0.rowID] == nil && $0.type != nil }

        await withTaskGroup(of: (String, Int??).self) { group in
            var pending = missing.makeIterator()

            func addNext() {
                guard let title = pending.next(), let type = title.type else { return }

                group.addTask {
                    // `nil` when the lookup failed; `.some(nil)` when the title has no rating.
                    let details = try? await client.details(type, tmdbID: title.id)
                    return (title.rowID, details.map(SeerrAgeRating.score(for:)))
                }
            }

            for _ in 0 ..< SeerrAgeRating.maxConcurrentLookups {
                addNext()
            }

            for await (rowID, score) in group {
                if let score {
                    scores[rowID] = score
                }
                if !Task.isCancelled {
                    addNext()
                }
            }
        }

        return candidates.filter { title in
            guard let score = scores[title.rowID] else { return false }

            return SeerrAgeRating.allows(score: score, limit: limit)
        }
    }
}
