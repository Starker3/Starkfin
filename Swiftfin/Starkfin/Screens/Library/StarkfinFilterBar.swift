//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Library/StarkfinFilterBar.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Browse's filter bar on iOS (part 2 spec §2): a scrolling row of chips. Search inside this library, Genre (a menu
/// that allows several and stays open, plan ruling R13), Unwatched, Sort, and Reset while a filter is on. It only
/// edits `FilterViewModel.currentFilters`; `StarkfinBrowseLibrary` debounces those into the grid, as on the Apple TV.
struct StarkfinFilterBar: View {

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

    private func genreSelection(_ genre: ItemGenre) -> Binding<Bool> {
        Binding {
            filters.genres.contains(genre)
        } set: { isOn in
            if isOn {
                if !viewModel.currentFilters.genres.contains(genre) {
                    viewModel.currentFilters.genres.append(genre)
                }
            } else {
                viewModel.currentFilters.genres.removeAll { $0 == genre }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(StarkfinTheme.dimText)
                .accessibilityHidden(true)

            TextField("Search", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .frame(width: 150)
        }
        .starkfinChip(isSelected: false)
    }

    private var genreMenu: some View {
        Menu {
            if viewModel.allFilters.genres.isEmpty {
                Text("No genres")
            }

            ForEach(viewModel.allFilters.genres, id: \.value) { genre in
                Toggle(genre.value, isOn: genreSelection(genre))
            }
        } label: {
            Label(FilterBarText.genres(selectedGenres), systemImage: ItemFilterType.genres.systemImage)
                .starkfinChip(isSelected: selectedGenres.isNotEmpty)
        }
        .menuActionDismissBehavior(.disabled)
        // VoiceOver reads every chosen genre, not the chip's "Comedy +1".
        .accessibilityLabel(
            selectedGenres.isEmpty ? "Genres" : "Genres: \(selectedGenres.joined(separator: ", "))"
        )
        .accessibilityAddTraits(selectedGenres.isNotEmpty ? .isSelected : [])
    }

    private var sortMenu: some View {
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
            .starkfinChip(isSelected: selectedSort != .name || isDescending)
        }
        // VoiceOver reads the order in words, not the chip's arrow.
        .accessibilityLabel(
            selectedSort.supportsDirection
                ? "Sort by \(selectedSort.title), \(isDescending ? "descending" : "ascending")"
                : "Sort by \(selectedSort.title)"
        )
        .accessibilityAddTraits(selectedSort != .name || isDescending ? .isSelected : [])
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                searchField

                genreMenu

                Button(action: toggleUnwatched) {
                    Label("Unwatched", systemImage: "eye.slash")
                }
                .buttonStyle(StarkfinChipButtonStyle(isSelected: isUnwatchedOnly))
                .accessibilityAddTraits(isUnwatchedOnly ? .isSelected : [])

                sortMenu

                if viewModel.hasActiveFilters {
                    Button(action: reset) {
                        Label("Reset", systemImage: "xmark")
                    }
                    .buttonStyle(StarkfinChipButtonStyle())
                }
            }
            .padding(.horizontal, EdgeInsets.edgePadding)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .background(StarkfinTheme.backgroundTop)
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
    }
}
