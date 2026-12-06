//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Library/StarkfinForYouProvider.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import JellyfinAPI
import StarkfinKit

/// For You rows for one library (spec 5.3): Continue Watching, Next Up (TV libraries), Recently Added
/// and up to 3 genre rows, all limited to that library. Empty or failed rows hide themselves.
struct StarkfinForYouProvider: ContentGroupProvider {

    @Injected(\.currentUserSession)
    var userSession: UserSession?

    let library: StarkfinLibrary

    /// The genre rows, kept across page rebuilds so a rebuild only fetches rows it doesn't have.
    private let genreRows = StarkfinGenreRowsHolder()

    var displayTitle: String {
        library.summary.name
    }

    var id: String {
        "starkfin-for-you-\(library.id)"
    }

    init(library: StarkfinLibrary) {
        self.library = library
    }

    func makeGroups(environment: Empty) async throws -> [any ContentGroup] {
        guard let userSession else { return [] }

        let libraryID = library.id
        let plan = LibraryRowPlan.make(collectionType: library.summary.collectionType)
        let genreItemTypes = plan.genreItemTypes.compactMap { BaseItemKind(rawValue: $0) }

        // Genre rows are optional: if the ranking fails, show the other rows anyway. A transport
        // failure (e.g. offline, nothing cached) is thrown instead, so the page shows Try again
        // rather than "No Results". When the server omits genre counts they are fetched in the
        // background and the genre rows arrive later (`StarkfinGenreRowsGroup`), so the other rows
        // don't wait.
        var ranking: StarkfinGenreLoader.Ranking = .ready([])
        if genreItemTypes.isNotEmpty {
            do {
                ranking = try await StarkfinGenreLoader.topGenres(
                    libraryID: libraryID,
                    itemTypes: genreItemTypes,
                    userSession: userSession
                )
            } catch where StarkfinGenreLoader.isTransportFailure(error) {
                throw error
            } catch {
                ranking = .ready([])
            }
        }

        var groups: [any ContentGroup] = []

        // Every row drops upstream's header button: it is an extra focus stop on each Up press and
        // shows glass on focus (A10X). Browse is the "see all" for this library.
        groups.append(
            PosterGroup(
                id: "starkfin-\(libraryID)-continue",
                library: ResumeItemsLibrary(mediaTypes: [.video], parentID: libraryID),
                displayTitle: "Continue Watching",
                posterDisplayType: .landscape,
                posterSize: .medium,
                environment: .init(isHeaderButtonEnabled: false, viewContext: .isInResume)
            )
        )

        if plan.showsNextUp {
            groups.append(
                PosterGroup(
                    id: "starkfin-\(libraryID)-next-up",
                    library: NextUpLibrary(parentID: libraryID),
                    displayTitle: "Next Up",
                    posterDisplayType: .landscape,
                    posterSize: .medium,
                    environment: .init(isHeaderButtonEnabled: false)
                )
            )
        }

        groups.append(
            PosterGroup(
                id: "starkfin-\(libraryID)-latest",
                library: LatestInLibrary(library: library.item),
                displayTitle: "Recently Added",
                posterDisplayType: .portrait,
                environment: .init(isHeaderButtonEnabled: false)
            )
        )

        let libraryItem = library.item
        let makeGenreRow: @MainActor (String) -> PosterGroup<ItemLibrary> = { genre in
            PosterGroup(
                id: "starkfin-\(libraryID)-genre-\(genre)",
                library: ItemLibrary(
                    parent: libraryItem,
                    filters: .init(
                        genres: [ItemGenre(stringLiteral: genre)],
                        itemTypes: genreItemTypes,
                        sortBy: [.communityRating],
                        sortOrder: [.descending]
                    )
                ),
                displayTitle: genre,
                posterDisplayType: .portrait,
                environment: .init(isHeaderButtonEnabled: false)
            )
        }

        if genreItemTypes.isNotEmpty {
            let viewModel = genreRows.viewModel ?? StarkfinGenreRowsViewModel(makeRow: makeGenreRow)
            genreRows.viewModel = viewModel
            viewModel.update(ranking: ranking)

            groups.append(StarkfinGenreRowsGroup(id: "starkfin-\(libraryID)-genres", viewModel: viewModel))
        }

        return groups
    }
}
