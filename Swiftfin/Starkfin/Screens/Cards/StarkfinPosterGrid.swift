//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

@MainActor
extension NavigationRoute {

    /// A row's whole list in Starkfin's grid (part 2 spec §1; plan ruling R12).
    static func starkfinFullList<Library: PagingLibrary>(
        library: Library,
        title: String,
        displayType: PosterDisplayType
    ) -> NavigationRoute where Library.Element: LibraryElement & Poster {
        NavigationRoute(id: "starkfin-full-list-\(library.parent.pagingLibraryID)") {
            StarkfinFullListPage(library: library, title: title, displayType: displayType)
        }
    }
}

/// A grid of Starkfin cards that loads more as it nears the end (part 2 spec §2: Browse, and a row's full list).
/// Posters are at least 100 points wide with 12 between and 16 at each side: three across on every iPhone held
/// upright, about six in landscape and eight on an iPad.
struct StarkfinPosterGrid<Library: PagingLibrary>: View where Library.Element: LibraryElement & Poster {

    @Router
    private var router

    @ObservedObject
    var viewModel: PagingLibraryViewModel<Library>

    let displayType: PosterDisplayType

    private var columns: [GridItem] {
        let minimum: CGFloat = displayType == .landscape ? 220 : 100
        return [GridItem(.adaptive(minimum: minimum), spacing: 12, alignment: .top)]
    }

    var body: some View {
        switch viewModel.state {
        case .initial, .refreshing:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .error:
            StarkfinInlineError(message: viewModel.error?.localizedDescription ?? L10n.unknownError) {
                viewModel.refresh()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .content:
            if viewModel.elements.isEmpty {
                ContentUnavailableView(L10n.noItems.localizedCapitalized, systemImage: "rectangle.on.rectangle.slash")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(viewModel.elements.elements) { element in
                            StarkfinCard(item: element, displayType: displayType) { namespace in
                                element.libraryDidSelectElement(router: router, in: namespace)
                            }
                            .onAppear {
                                if element.id == viewModel.elements.last?.id {
                                    viewModel.getNextPage()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if viewModel.background.is(.gettingNextPage) {
                        ProgressView()
                            .padding()
                    }
                }
                .scrollIndicators(.hidden)
                .withViewContext(.isThumb)
                .refreshable {
                    await viewModel.background.refresh()
                }
            }
        }
    }
}

/// A row's full list: its library in the grid, under the row's title.
struct StarkfinFullListPage<Library: PagingLibrary>: View where Library.Element: LibraryElement & Poster {

    @StateObject
    private var viewModel: PagingLibraryViewModel<Library>

    private let title: String
    private let displayType: PosterDisplayType

    init(library: Library, title: String, displayType: PosterDisplayType) {
        self._viewModel = StateObject(wrappedValue: PagingLibraryViewModel(library: library))
        self.title = title
        self.displayType = displayType
    }

    var body: some View {
        StarkfinPosterGrid(viewModel: viewModel, displayType: displayType)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .starkfinBackground()
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .onFirstAppear {
                viewModel.refresh()
            }
    }
}
