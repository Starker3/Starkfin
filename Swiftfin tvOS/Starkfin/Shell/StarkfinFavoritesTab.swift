//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import SwiftUI

extension TabItem {

    static let starkfinFavoritesID = "starkfin-favorites"

    /// The sidebar's Favorites entry, after the libraries (owner 21 Nov, NER-1003): every favourite movie, show and
    /// episode in the library grid, as the Collections tab shows its library. Only added while the profile has a
    /// favourite (`StarkfinTabView`).
    static var starkfinFavorites: TabItem {
        TabItem(
            id: starkfinFavoritesID,
            title: L10n.favorites,
            systemImage: "heart.fill"
        ) {
            PagingLibraryView(library: ItemLibrary.starkfinFavorites())
                // Episode cards named by their show, as on Home.
                    .environment(\.starkfinEpisodeCardLabels, true)
                    .toolbar(.hidden, for: .navigationBar)
        }
    }
}

/// Whether the profile has a favourite, for the sidebar's Favorites entry (NER-1003). It loads one favourite and,
/// like Home's row, reloads when a heart is toggled anywhere (a user data change in the session's item store).
@MainActor
final class StarkfinFavoritesProbe: ObservableObject {

    @Published
    private(set) var hasFavorites = false

    private let viewModel: PagingLibraryViewModel<ItemLibrary>
    private var cancellable: AnyCancellable?

    init(userSession: UserSession?) {
        viewModel = PagingLibraryViewModel(library: .starkfinFavorites(), pageSize: 1, userSession: userSession)
        cancellable = viewModel.$elements
            .map(\.isNotEmpty)
            .removeDuplicates()
            .sink { [weak self] hasFavorites in
                self?.hasFavorites = hasFavorites
            }
    }

    /// Loads, or reloads quietly once loaded (a wake from sleep can miss the server's change messages).
    func refresh() {
        if viewModel.state == .initial || viewModel.state == .error {
            viewModel.refresh()
        } else {
            viewModel.background.refresh()
        }
    }
}
