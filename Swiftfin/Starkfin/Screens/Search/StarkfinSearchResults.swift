//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Search/StarkfinSearchResults.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// iOS combines episodes too (NER-984); the Apple TV follows once the owner has checked it.

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Search's library results on iOS (part 2 spec §2): rows by type (Movies, Shows, Episodes, People), drawn with
/// Starkfin's cards; when there are only a few movies, shows and episodes (`SearchCombinedRow`), they share one row in
/// the first of those rows' place, each poster badged with its type. Part 3 adds "not on this server" below.
struct StarkfinSearchResults: View {

    private struct Combined {
        let movies: PosterGroup<ItemLibrary>?
        let series: PosterGroup<ItemLibrary>?
        let episodes: PosterGroup<ItemLibrary>?

        var all: [PosterGroup<ItemLibrary>] {
            [movies, series, episodes].compactMap(\.self)
        }
    }

    let groups: [any ContentGroup]

    /// `ItemTypeContentGroupProvider` ids end in the item type.
    private func group(_ itemType: BaseItemKind) -> PosterGroup<ItemLibrary>? {
        groups.first { $0.id.hasSuffix("-\(itemType.rawValue)") } as? PosterGroup<ItemLibrary>
    }

    /// Every result is on its group's first page: the limit is far below the page size.
    private var combined: Combined? {
        let movies = group(.movie), series = group(.series), episodes = group(.episode)
        guard SearchCombinedRow.combines(
            movies: movies?.viewModel.elements.count ?? 0,
            series: series?.viewModel.elements.count ?? 0,
            episodes: episodes?.viewModel.elements.count ?? 0
        ) else { return nil }

        return Combined(movies: movies, series: series, episodes: episodes)
    }

    var body: some View {
        Group {
            if let combined {
                let ids = Set(combined.all.map(\.id))
                let firstID = groups.first { ids.contains($0.id) }?.id
                VStack(alignment: .leading, spacing: StarkfinGroupStack.spacing) {
                    ForEach(groups, id: \.id) { group in
                        if group.id == firstID {
                            StarkfinCombinedPosterRow(
                                movies: combined.movies?.viewModel,
                                series: combined.series?.viewModel,
                                episodes: combined.episodes?.viewModel
                            )
                        } else if !ids.contains(group.id) {
                            StarkfinGroupStack(groups: [group])
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            } else {
                StarkfinGroupStack(groups: groups)
            }
        }
        .padding(.vertical, 12)
    }
}

/// Movies, then shows, then episodes, in one row of portrait posters (an episode shows its series poster, named by its
/// show) with a plain title (everything is shown, so no "see all").
private struct StarkfinCombinedPosterRow: View {

    let movies: PagingLibraryViewModel<ItemLibrary>?
    let series: PagingLibraryViewModel<ItemLibrary>?
    let episodes: PagingLibraryViewModel<ItemLibrary>?

    private var title: String {
        switch (movies != nil, series != nil, episodes != nil) {
        case (true, true, false): "\(L10n.movies) & \(L10n.tvShows)"
        case (true, false, true): "\(L10n.movies) & episodes"
        case (false, true, true): "\(L10n.tvShows) & episodes"
        default: "Results"
        }
    }

    var body: some View {
        let elements = [movies, series, episodes].compactMap(\.self).flatMap(\.elements.elements)
        StarkfinCardRow(
            title: title,
            elements: elements,
            displayType: .portrait,
            openFullList: nil,
            isShort: true
        )
        .environment(\.starkfinPosterTypeBadge, true)
        .environment(\.starkfinEpisodeCardLabels, true)
    }
}
