//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Library/StarkfinBrowseLibrary.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Combine
import JellyfinAPI
import SwiftUI

/// Browse grid for one library: upstream's `ItemLibrary` query and cells, with Starkfin's horizontal
/// filter bar instead of upstream's vertical filter strip and letter picker.
@MainActor
struct StarkfinBrowseLibrary: MediaLibrary {

    typealias Environment = ItemLibrary.Environment

    private let base: ItemLibrary

    init(library: BaseItemDto) {
        self.base = ItemLibrary(parent: library, filters: .default)
    }

    var filterViewModel: FilterViewModel {
        base.filterViewModel
    }

    var parent: BaseItemDto {
        base.parent
    }

    /// Starts from the filters already chosen, so reopening Browse loads the right first page.
    var environment: Environment? {
        .init(
            grouping: base.environment?.grouping,
            filters: filterViewModel.staticFilters.union(filterViewModel.currentFilters)
        )
    }

    func retrievePage(
        environment: Environment,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        try await base.retrievePage(environment: environment, pageState: pageState)
    }

    func materialize(_ page: [ItemPatch], pageState: LibraryPageState) throws -> [ItemEntry] {
        try base.materialize(page, pageState: pageState)
    }

    func includes(_ element: ItemEntry, environment: Environment) -> Bool {
        base.includes(element, environment: environment)
    }

    func shouldRefreshForUserDataChange(environment: Environment) -> Bool {
        base.shouldRefreshForUserDataChange(environment: environment)
    }

    func libraryStyleOptions(environment: Environment) -> LibraryStyleOptions {
        base.libraryStyleOptions(environment: environment)
    }

    func makeLibraryBody(
        viewModel: PagingLibraryViewModel<Self>,
        @ViewBuilder content: @escaping () -> some View
    ) -> AnyView {
        StarkfinBrowseBody(
            filterViewModel: filterViewModel,
            viewModel: viewModel,
            content: content
        )
        .eraseToAnyView()
    }
}

/// Puts the filter bar above the grid and feeds filter changes into the grid's query.
/// Search uses `filters.query` (Jellyfin `searchTerm`), so it stays inside this library and
/// combines with genre, Unwatched and sort.
private struct StarkfinBrowseBody<Content: View>: View {

    @ObservedObject
    private var filterViewModel: FilterViewModel
    @ObservedObject
    private var viewModel: PagingLibraryViewModel<StarkfinBrowseLibrary>

    private let content: Content

    init(
        filterViewModel: FilterViewModel,
        viewModel: PagingLibraryViewModel<StarkfinBrowseLibrary>,
        @ViewBuilder content: () -> Content
    ) {
        self.filterViewModel = filterViewModel
        self.viewModel = viewModel
        self.content = content()
    }

    var body: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                StarkfinFilterBar(viewModel: filterViewModel)
            }
            .onFirstAppear {
                // Genre names for the genre sheet, limited to this library.
                guard filterViewModel.allFilters.genres.isEmpty else { return }

                Task {
                    await filterViewModel.getQueryFilters()
                }
            }
            .onReceive(
                filterViewModel.$currentFilters
                    .map { [staticFilters = filterViewModel.staticFilters] filters in
                        staticFilters.union(filters)
                    }
                    .removeDuplicates()
                    .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            ) { filters in
                guard viewModel.environment.filters != filters else { return }

                viewModel.environment.filters = filters
            }
    }
}
