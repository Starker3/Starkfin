//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Shell/StarkfinLibrary.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import Logging
import SwiftUI

/// A Jellyfin library that gets its own sidebar tab.
struct StarkfinLibrary: Identifiable {

    private static let logger = Logger.swiftfin()

    let summary: LibrarySummary
    let item: BaseItemDto

    var id: String {
        summary.id
    }

    @MainActor
    var tabItem: TabItem {
        if summary.collectionType == CollectionType.livetv.rawValue {
            return .liveTV
        }

        return TabItem(
            id: "library-\(summary.id)",
            title: summary.name,
            systemImage: SidebarLibraries.systemImage(for: summary.collectionType)
        ) {
            Group {
                if LibraryRowPlan.usesStarkfinLibrary(collectionType: summary.collectionType) {
                    StarkfinLibraryView(library: self)
                } else {
                    // Collections keep upstream's library view.
                    PagingLibraryView(library: ItemLibrary(parent: item, filters: .default))
                }
            }
            // iOS: the navigation bar stays, with the library's name and Back (part 2 spec §1).
        }
    }

    /// The user's libraries in server order, or `nil` on any failure. A profile that sees no library
    /// gets `[]`, which is an answer, not a failure (NER-868 L8); either way StarkfinTabView falls back
    /// to upstream's Media tab.
    static func load(for userSession: UserSession?) async -> [StarkfinLibrary]? {
        guard let userSession else { return nil }

        do {
            let parameters = Paths.GetUserViewsParameters(userID: userSession.user.id)
            async let views = userSession.client.send(Paths.getUserViews(parameters: parameters))
            async let currentUser = userSession.client.send(Paths.getCurrentUser)

            let excludedIDs = try await Set(currentUser.value.configuration?.myMediaExcludes ?? [])
            let items = try await views.value.items ?? []

            let itemsByID = Dictionary(
                items.compactMap { item in item.id.map { ($0, item) } },
                uniquingKeysWith: { first, _ in first }
            )
            let summaries = items.compactMap { item -> LibrarySummary? in
                guard let id = item.id else { return nil }

                return LibrarySummary(id: id, name: item.displayTitle, collectionType: item.collectionType?.rawValue)
            }

            return SidebarLibraries.visible(summaries, excludedIDs: excludedIDs).compactMap { summary in
                itemsByID[summary.id].map { StarkfinLibrary(summary: summary, item: $0) }
            }
        } catch {
            logger.error(
                "Unable to load libraries",
                metadata: ["error": .string(error.localizedDescription)]
            )

            return nil
        }
    }
}
