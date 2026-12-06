//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Detail/StarkfinItemDetailProvider.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Combine
import JellyfinAPI
import SwiftUI

/// Data for the Starkfin detail page. Upstream's `ItemContentGroupProvider` (`base`) does the
/// loading: one full-item fetch, the play target (the next-up episode for series), local trailers,
/// and the Watched / Favourite / version actions. This provider only picks Starkfin's sections.
final class StarkfinItemDetailProvider: ViewModel, ContentGroupProvider {

    let base: ItemContentGroupProvider
    /// The season to select first (a season route opens its series page with this season).
    let initialSeasonID: String?

    /// The season picked in the Episodes section. The "•••" menu marks this season watched.
    @Published
    var selectedSeason: PagingLibraryViewModel<EpisodeLibrary>?

    /// Whether `base` has finished its first load, so a nil play target really means "nothing to play".
    @Published
    private(set) var hasLoaded = false

    var id: String {
        "starkfin-item-\(base.id)"
    }

    var displayTitle: String {
        base.displayTitle
    }

    var refreshRequests: AnyPublisher<Void, Never> {
        base.refreshRequests
    }

    init(item: BaseItemDto, initialSeasonID: String? = nil) {
        self.base = ItemContentGroupProvider(item: item)
        self.initialSeasonID = initialSeasonID
        super.init()
    }

    func makeGroups(environment: Empty) async throws -> [any ContentGroup] {
        // Loads the full item, play target and trailers into `base`. Upstream's own sections are
        // built but never refreshed, so they cost no requests and are dropped here.
        _ = try await base.makeGroups(environment: environment)

        if !hasLoaded {
            hasLoaded = true
        }

        let item = base.item
        guard let itemID = item.id else { return [] }

        var groups: [any ContentGroup] = [
            StarkfinDetailHeroGroup(provider: self),
        ]

        switch item.type {
        case .series:
            groups.append(
                StarkfinEpisodesGroup(
                    provider: self,
                    series: item,
                    preferredSeasonID: initialSeasonID ?? base.playbackIntent?.item.seasonID,
                    preferredEpisodeID: base.playbackIntent?.item.id
                )
            )

        case .episode:
            if let seriesID = item.seriesID {
                groups.append(
                    StarkfinEpisodesGroup(
                        provider: self,
                        series: BaseItemDto(id: seriesID, name: item.seriesName, type: .series),
                        preferredSeasonID: item.seasonID,
                        preferredEpisodeID: itemID
                    )
                )
            }

        default:
            break
        }

        // Rows below turn off upstream's header button: it draws glass when focused (A10X), and
        // none of these rows has a "see all" grid worth a focus stop.
        if let people = item.mergedPeople, people.isNotEmpty {
            groups.append(
                PosterGroup(
                    id: "starkfin-detail-cast",
                    library: StaticLibrary(
                        title: L10n.castAndCrew.localizedCapitalized,
                        id: "cast-and-crew-\(itemID)",
                        elements: people
                    ),
                    displayTitle: L10n.castAndCrew.localizedCapitalized,
                    posterDisplayType: .portrait,
                    posterSize: .small,
                    environment: .init(isHeaderButtonEnabled: false)
                )
            )
        }

        // Hidden when empty: PosterGroup only resolves once it has elements.
        groups.append(
            PosterGroup(
                id: "starkfin-detail-extras",
                library: SpecialFeaturesLibrary(itemID: itemID),
                displayTitle: "Extras",
                posterDisplayType: .landscape,
                posterSize: .small,
                environment: .init(isHeaderButtonEnabled: false)
            )
        )

        if item.type != .episode {
            groups.append(
                PosterGroup(
                    id: "starkfin-detail-similar",
                    library: SimilarItemsLibrary(itemID: itemID, itemType: item.type),
                    displayTitle: "More Like This",
                    posterDisplayType: .portrait,
                    posterSize: .small,
                    environment: .init(isHeaderButtonEnabled: false)
                )
            )
        }

        return groups
    }

    /// Marks the selected season watched, or unwatched if it already is, and gets its episodes
    /// reloaded exactly once.
    func toggleSelectedSeasonPlayed() async {
        guard let season = selectedSeason else { return }

        do {
            let userSession = try requireUserSession()
            let isPlayed = season.library.parent.userData?.isPlayed == true

            try await userSession.setPlayed(season.library.$parent, to: !isPlayed)

            // A series page rebuilds on its own when a season's user data changes
            // (`ItemContentGroupProvider.refreshRequests`), and the rebuild reloads the selected
            // season in place. Episode pages don't rebuild, so reload here.
            if base.item.type != .series {
                await season.background.refresh()
            }

            // The season's parent publishes on its own object; the "•••" menu observes this provider.
            objectWillChange.send()
        } catch {
            base.actionError = error
        }
    }
}
