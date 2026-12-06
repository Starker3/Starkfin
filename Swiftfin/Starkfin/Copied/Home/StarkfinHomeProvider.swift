//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Home/StarkfinHomeProvider.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import JellyfinAPI

/// Starkfin Home (spec 5.2): a focus-driven hero, then Continue Watching, Next Up, Favorites (NER-1003) and
/// Recently Added per library. Rows reuse upstream's `PosterGroup`; empty rows hide themselves.
struct StarkfinHomeProvider: ContentGroupProvider {

    @Injected(\.currentUserSession)
    var userSession: UserSession?

    let displayTitle: String = "Home"
    let id: String = "starkfin-home"

    /// The Favorites row (owner 21 Nov, NER-1003). The Apple TV turns it on; the iOS copy's Home leaves it off.
    let showsFavorites: Bool

    init(showsFavorites: Bool = false) {
        self.showsFavorites = showsFavorites
    }

    func makeGroups(environment: Empty) async throws -> [any ContentGroup] {
        guard let userSession else { return [] }

        let parameters = Paths.GetUserViewsParameters(userID: userSession.user.id)
        let userViews = try await userSession.send(Paths.getUserViews(parameters: parameters))
        let excludedLibraryIDs = userSession.user.data.configuration?.latestItemsExcludes ?? []

        // Same library rules as upstream's DefaultContentGroupProvider.
        let libraries = (userViews.value.items ?? [])
            .subtracting(excludedLibraryIDs, using: \.id)
            .intersecting(
                [
                    .homevideos,
                    .movies,
                    .musicvideos,
                    .tvshows,
                ],
                using: \.collectionType
            )

        // Every row drops upstream's header button: it is an extra focus stop on each Up press and
        // shows glass on focus (A10X). A library's full list is in its Browse section.
        let continueWatching = PosterGroup(
            id: "starkfin-home-continue",
            library: ResumeItemsLibrary(mediaTypes: [.video]),
            displayTitle: "Continue Watching",
            posterDisplayType: .landscape,
            posterSize: .medium,
            environment: .init(isHeaderButtonEnabled: false, viewContext: .isInResume)
        )

        let nextUp = PosterGroup(
            id: "starkfin-home-next-up",
            library: NextUpLibrary(),
            displayTitle: "Next Up",
            posterDisplayType: .landscape,
            posterSize: .medium,
            environment: .init(isHeaderButtonEnabled: false)
        )

        // The profile's favourite movies, shows and episodes by name; hidden while there are none. A heart toggled
        // anywhere changes its user data, which reloads the row (`ItemLibrary.shouldRefreshForUserDataChange`).
        let favorites = showsFavorites ? PosterGroup(
            id: "starkfin-home-favorites",
            library: ItemLibrary.starkfinFavorites(),
            displayTitle: L10n.favorites,
            posterDisplayType: .portrait,
            environment: .init(isHeaderButtonEnabled: false)
        ) : nil

        let recentlyAdded = libraries.map { library in
            PosterGroup(
                id: "starkfin-home-latest-\(library.id ?? library.displayTitle)",
                library: LatestInLibrary(library: library),
                displayTitle: "Recently Added in \(library.displayTitle)",
                posterDisplayType: .portrait,
                environment: .init(isHeaderButtonEnabled: false)
            )
        }

        let hero = StarkfinHeroGroup(
            id: "starkfin-home-hero",
            resume: continueWatching.viewModel,
            latest: recentlyAdded.map(\.viewModel),
            rows: [StarkfinHomeRowReference(continueWatching), StarkfinHomeRowReference(nextUp)]
                + (favorites.map { [StarkfinHomeRowReference($0)] } ?? [])
                + recentlyAdded.map(StarkfinHomeRowReference.init)
        )

        // Rows publish their id while focused, so the hero knows when focus enters the first row.
        var groups: [any ContentGroup] = [
            hero,
            StarkfinHomeRowGroup(base: continueWatching),
            StarkfinHomeRowGroup(base: nextUp),
        ]
        if let favorites {
            groups.append(StarkfinHomeRowGroup(base: favorites))
        }
        for group in recentlyAdded {
            groups.append(StarkfinHomeRowGroup(base: group))
        }
        return groups
    }
}

extension ItemLibrary {

    /// The profile's favourite movies, shows and episodes from every library, sorted by name (NER-1003): Home's
    /// Favorites row and the sidebar's Favorites page. The server applies the profile's parental limits. The filters
    /// are static, so the grid's filter bar can't clear them.
    static func starkfinFavorites() -> ItemLibrary {
        ItemLibrary(
            parent: BaseItemDto(name: L10n.favorites),
            staticFilters: ItemFilterCollection(
                itemTypes: [.movie, .series, .episode],
                traits: [.isFavorite]
            )
        )
    }
}
