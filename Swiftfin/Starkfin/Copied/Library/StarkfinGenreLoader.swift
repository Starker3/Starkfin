//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Library/StarkfinGenreLoader.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import Foundation
import JellyfinAPI
import StarkfinKit

extension GenreRankings: @retroactive Defaults.Serializable {}
extension GenreRankings: Storable {}

extension StoredValues.Keys.User {

    /// The profile's For You genre rankings by library (NER-823).
    static func starkfinGenreRankings(id: String) -> StoredValues.Key<GenreRankings> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinGenreRankings", default: GenreRankings())
    }
}

/// The library's most-populated genres for For You (spec 5.3), stored per profile on the TV for
/// `GenreRowsCache.timeToLive`, so reopening For You or the app doesn't count them again (NER-823).
@MainActor
enum StarkfinGenreLoader {

    /// How the ranking arrives.
    enum Ranking {

        /// `/Genres` carried item counts, so the ranking is known at once.
        case ready([String])
        /// The server omitted `ChildCount`: the counts are being fetched by `task`, which is shared by
        /// every caller for the same library and stores the ranking when it finishes.
        case counting(Task<[String], any Error>)
    }

    /// Count requests in flight at once when the server omits `ChildCount` (A10X, home network).
    private static let maximumConcurrentCounts = 4

    private static var countingTasks: [String: Task<[String], any Error>] = [:]

    /// True for network failures (`URLError`, other than cancellation). Callers treat these as
    /// "the server is unreachable" rather than "no genre rows".
    nonisolated static func isTransportFailure(_ error: any Error) -> Bool {
        guard let urlError = error as? URLError else { return false }

        return urlError.code != .cancelled
    }

    /// The ranking from the stored one or from one `/Genres` request. When the server omits `ChildCount`,
    /// the per-genre counts run in the background and the result is `.counting`, so the caller can
    /// show its other rows first.
    static func topGenres(
        libraryID: String,
        itemTypes: [BaseItemKind],
        userSession: UserSession
    ) async throws -> Ranking {
        let userID = userSession.user.id
        let key = "\(userID)/\(libraryID)"

        if let stored = storedGenres(libraryID: libraryID, userID: userID) {
            return .ready(stored)
        }

        if let counting = countingTasks[key] {
            return .counting(counting)
        }

        var parameters = Paths.GetGenresParameters()
        parameters.enableImages = false
        parameters.includeItemTypes = itemTypes
        parameters.parentID = libraryID
        parameters.userID = userSession.user.id

        let response = try await userSession.client.send(Paths.getGenres(parameters: parameters))
        let genres = (response.value.items ?? []).compactMap { genre -> (name: String, count: Int?)? in
            guard let name = genre.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

            return (name, genre.childCount)
        }

        // Another caller may have finished while the request was in flight.
        if let stored = storedGenres(libraryID: libraryID, userID: userID) {
            return .ready(stored)
        }

        if genres.contains(where: { $0.count != nil }) {
            let top = GenreRows.top(genres.map { GenreCount(name: $0.name, itemCount: $0.count ?? 0) })
            store(top, libraryID: libraryID, userID: userID)
            return .ready(top)
        }

        if let counting = countingTasks[key] {
            return .counting(counting)
        }

        let names = genres.map(\.name)
        let counting = Task<[String], any Error> {
            defer { countingTasks[key] = nil }

            let counts = try await countItems(
                genres: names,
                libraryID: libraryID,
                itemTypes: itemTypes,
                userSession: userSession
            )
            let top = GenreRows.top(counts)
            store(top, libraryID: libraryID, userID: userID)
            return top
        }
        countingTasks[key] = counting
        return .counting(counting)
    }

    private static func storedGenres(libraryID: String, userID: String) -> [String]? {
        StoredValues[.User.starkfinGenreRankings(id: userID)].genres(libraryID: libraryID, now: .now)
    }

    private static func store(_ genres: [String], libraryID: String, userID: String) {
        var rankings = StoredValues[.User.starkfinGenreRankings(id: userID)]
        rankings.store(genres, libraryID: libraryID, now: .now)
        StoredValues[.User.starkfinGenreRankings(id: userID)] = rankings
    }

    /// Fallback for servers that don't return `ChildCount` from `/Genres`: one `limit=0` count query per
    /// genre, `maximumConcurrentCounts` at a time, over every genre so the ranking isn't alphabetical.
    private static func countItems(
        genres: [String],
        libraryID: String,
        itemTypes: [BaseItemKind],
        userSession: UserSession
    ) async throws -> [GenreCount] {
        try await withThrowingTaskGroup(of: GenreCount.self) { group in
            var counts: [GenreCount] = []
            counts.reserveCapacity(genres.count)

            // Start the first few, then one more for each that finishes.
            var remaining = genres[...]

            for _ in 0 ..< maximumConcurrentCounts {
                guard let name = remaining.popFirst() else { break }

                group.addTask {
                    try await countItems(genre: name, libraryID: libraryID, itemTypes: itemTypes, userSession: userSession)
                }
            }

            while let count = try await group.next() {
                counts.append(count)

                if let name = remaining.popFirst() {
                    group.addTask {
                        try await countItems(genre: name, libraryID: libraryID, itemTypes: itemTypes, userSession: userSession)
                    }
                }
            }

            return counts
        }
    }

    private static func countItems(
        genre: String,
        libraryID: String,
        itemTypes: [BaseItemKind],
        userSession: UserSession
    ) async throws -> GenreCount {
        var parameters = Paths.GetItemsParameters()
        parameters.enableImages = false
        parameters.enableTotalRecordCount = true
        parameters.enableUserData = false
        parameters.genres = [genre]
        parameters.includeItemTypes = itemTypes
        parameters.isRecursive = true
        parameters.limit = 0
        parameters.parentID = libraryID
        parameters.userID = userSession.user.id

        let response = try await userSession.client.send(Paths.getItems(parameters: parameters))
        return GenreCount(name: genre, itemCount: response.value.totalRecordCount ?? 0)
    }
}
