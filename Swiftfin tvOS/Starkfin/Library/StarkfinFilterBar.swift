//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

/// Browse filter bar (spec 5.3): in-library search, genres, Unwatched, sort, reset.
/// It only edits `FilterViewModel.currentFilters`; `StarkfinBrowseLibrary` debounces those into the grid.
struct StarkfinFilterBar: View {

    private enum Field: Hashable {
        case search
        case genres
        case unwatched
        case sort
        case reset
    }

    @FocusState
    private var focusedField: Field?

    @Router
    private var router

    @ObservedObject
    var viewModel: FilterViewModel

    @State
    private var searchText = ""

    private var filters: ItemFilterCollection {
        viewModel.currentFilters
    }

    private var selectedSort: BrowseSort {
        BrowseSort(sortKey: filters.sortBy.first?.rawValue) ?? .name
    }

    private var isDescending: Bool {
        filters.sortOrder.first == .descending
    }

    private var isUnwatchedOnly: Bool {
        filters.traits.contains(.isUnplayed)
    }

    private var selectedGenres: [String] {
        filters.genres.map(\.value)
    }

    private var sortSelection: Binding<BrowseSort> {
        Binding {
            selectedSort
        } set: { sort in
            viewModel.currentFilters.sortBy = [ItemSortBy(rawValue: sort.rawValue) ?? .sortName]
            viewModel.currentFilters.sortOrder = [sort.defaultDescending ? .descending : .ascending]
        }
    }

    private var descendingSelection: Binding<Bool> {
        Binding {
            isDescending
        } set: { descending in
            viewModel.currentFilters.sortOrder = [descending ? .descending : .ascending]
        }
    }

    var body: some View {
        HStack(spacing: 24) {
            TextField("Search", text: $searchText)
                .frame(width: 440)
                .focused($focusedField, equals: .search)

            Button {
                // Upstream's multi-select genre sheet.
                router.route(to: .filter(type: .genres, viewModel: viewModel))
            } label: {
                Label(FilterBarText.genres(selectedGenres), systemImage: ItemFilterType.genres.systemImage)
            }
            .buttonStyle(StarkfinChipButtonStyle(isSelected: selectedGenres.isNotEmpty))
            .focused($focusedField, equals: .genres)

            Button(action: toggleUnwatched) {
                Label("Unwatched", systemImage: "eye.slash")
            }
            .buttonStyle(StarkfinChipButtonStyle(isSelected: isUnwatchedOnly))
            .focused($focusedField, equals: .unwatched)

            Menu {
                Picker("Sort By", selection: sortSelection) {
                    ForEach(BrowseSort.allCases) { sort in
                        Text(sort.title)
                            .tag(sort)
                    }
                }

                if selectedSort.supportsDirection {
                    Picker("Order", selection: descendingSelection) {
                        Text("Ascending")
                            .tag(false)
                        Text("Descending")
                            .tag(true)
                    }
                }
            } label: {
                Label(
                    FilterBarText.sort(selectedSort, descending: isDescending),
                    systemImage: ItemFilterType.sortBy.systemImage
                )
                .starkfinChip(
                    isSelected: selectedSort != .name || isDescending,
                    isFocused: focusedField == .sort
                )
            }
            .menuStyle(.borderlessButton)
            .focused($focusedField, equals: .sort)

            if viewModel.hasActiveFilters {
                Button(action: reset) {
                    Label("Reset", systemImage: "xmark")
                }
                .buttonStyle(StarkfinChipButtonStyle())
                .focused($focusedField, equals: .reset)
            }

            Spacer(minLength: 0)
        }
        .edgePadding(.horizontal)
        .padding(.vertical, 20)
        .background(StarkfinTheme.backgroundTop)
        .focusSection()
        .onAppear {
            searchText = filters.query ?? ""
        }
        .onChange(of: searchText) { _, text in
            viewModel.currentFilters.query = text.nilIfBlank
        }
    }

    private func toggleUnwatched() {
        if isUnwatchedOnly {
            viewModel.currentFilters.traits.removeAll { $0 == .isUnplayed }
        } else {
            viewModel.currentFilters.traits.append(.isUnplayed)
        }
    }

    private func reset() {
        searchText = ""
        viewModel.reset(filterType: nil)
        // The Reset chip disappears once nothing is filtered; move focus off it first.
        focusedField = .search
    }
}
