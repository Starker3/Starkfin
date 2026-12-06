//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Requests/StarkfinLibraryLookup.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import Logging
import StarkfinKit

/// Finds the Jellyfin copy of an available Seerr title (spec 5.7). Prefers Seerr's own link
/// (`media.jellyfinMediaId`); otherwise searches the library by title and matches the TMDB provider id,
/// because the SDK's `/Items` parameters have no provider-id filter.
@MainActor
enum StarkfinLibraryLookup {

    private static let logger = Logger.swiftfin()
    private static let searchLimit = 20

    static func item(
        tmdbID: Int,
        mediaType: SeerrMediaType,
        title: String?,
        jellyfinMediaID: String?,
        seerr: SeerrConnection? = nil,
        userSession: UserSession?
    ) async -> BaseItemDto? {
        guard let userSession else { return nil }

        // A failed `ids=` fetch falls through to the title search.
        if let jellyfinMediaID = jellyfinMediaID?.nilIfBlank {
            var parameters = Paths.GetItemsParameters()
            parameters.userID = userSession.user.id
            parameters.ids = [jellyfinMediaID]

            if let response = try? await userSession.client.send(Paths.getItems(parameters: parameters)),
               let item = response.value.items?.first
            {
                return item
            }
        }

        // The card's title may not have loaded yet: ask Seerr for it.
        var title = title?.nilIfBlank
        if title == nil, let seerr {
            title = await (try? seerr.client.details(mediaType, tmdbID: tmdbID))?.displayTitle.nilIfBlank
        }

        guard !Task.isCancelled, let title else { return nil }

        do {

            var parameters = Paths.GetItemsParameters()
            parameters.userID = userSession.user.id
            parameters.searchTerm = title
            parameters.includeItemTypes = [mediaType == .movie ? .movie : .series]
            parameters.isRecursive = true
            parameters.hasTmdbID = true
            parameters.fields = [.providerIDs]
            parameters.limit = searchLimit

            let items = try await userSession.client.send(Paths.getItems(parameters: parameters)).value.items ?? []

            return TMDBLibraryMatch.firstIndex(in: items.map(\.providerIDs), tmdbID: tmdbID).map { items[$0] }
        } catch {
            logger.error(
                "Unable to find the library item for a request",
                metadata: ["error": .string(error.localizedDescription)]
            )
            return nil
        }
    }
}
