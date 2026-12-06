//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Search's library results. Like `ContentGroupVStack`, except that a few movies and shows
/// (`SearchCombinedRow`) share one "Movies & TV shows" row, in the Movies row's place, each poster
/// badged with its type.
struct StarkfinSearchResults: View {

    private struct Pair {
        let movies: PosterGroup<ItemLibrary>
        let series: PosterGroup<ItemLibrary>
    }

    let groups: [any ContentGroup]

    /// `ItemTypeContentGroupProvider` ids end in the item type.
    private func group(_ itemType: BaseItemKind) -> PosterGroup<ItemLibrary>? {
        groups.first { $0.id.hasSuffix("-\(itemType.rawValue)") } as? PosterGroup<ItemLibrary>
    }

    /// Every result is on its group's first page: the limit is far below the page size.
    private var pair: Pair? {
        guard let movies = group(.movie), let series = group(.series),
              SearchCombinedRow.combines(movies: movies.viewModel.elements.count, series: series.viewModel.elements.count)
        else { return nil }

        return Pair(movies: movies, series: series)
    }

    private func makeGroupBody(_ group: some ContentGroup) -> some View {
        group.body(with: group.viewModel)
    }

    var body: some View {
        if let pair {
            VStack(alignment: .leading, spacing: 60) {
                ForEach(groups, id: \.id) { group in
                    if group.id == pair.movies.id {
                        StarkfinCombinedPosterRow(
                            movies: pair.movies.viewModel,
                            series: pair.series.viewModel,
                            group: pair.movies
                        )
                        .coordinatedFocus(group.id)
                    } else if group.id != pair.series.id {
                        makeGroupBody(group)
                            .eraseToAnyView()
                            .coordinatedFocus(group.id)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            ContentGroupVStack(groups: groups)
        }
    }
}

/// Movies, then shows, in one poster row with a plain header (no "see all": everything is shown).
private struct StarkfinCombinedPosterRow: View {

    @ObservedObject
    var movies: PagingLibraryViewModel<ItemLibrary>
    @ObservedObject
    var series: PagingLibraryViewModel<ItemLibrary>

    @Router
    private var router
    @Environment(\.starkfinDidOpenSearchResult)
    private var didOpenSearchResult

    /// The Movies group, for its poster style.
    let group: PosterGroup<ItemLibrary>

    private var title: String {
        "\(L10n.movies) & \(L10n.tvShows)"
    }

    var body: some View {
        ContentGroupSection {
            PosterHStack(
                elements: movies.elements.elements + series.elements.elements,
                displayType: group.posterDisplayType,
                size: group.posterSize
            ) { element, namespace in
                didOpenSearchResult?()
                element.libraryDidSelectElement(router: router, in: namespace)
            }
            .environment(\.starkfinPosterTypeBadge, true)
            .focusSection()
        } header: {
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
                .lineLimit(1)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .edgePadding(.horizontal)
                .accessibilityAddTraits(.isHeader)
        }
        .withViewContext(group.environment.viewContext)
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
