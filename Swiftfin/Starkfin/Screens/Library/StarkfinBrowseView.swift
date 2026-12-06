//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Objects/PagingLibrary/PagingLibraryView/PagingLibraryView.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import SwiftUI

/// Browse on iOS (part 2 spec §2): the copied `StarkfinBrowseLibrary` (its query, and its body that puts the filter bar
/// above the grid and feeds filter changes into the query) around Starkfin's poster grid, with upstream's paging view
/// model and `FilterViewModel`, as on the Apple TV. It loads only once Browse is opened (`StarkfinLibraryView`).
struct StarkfinBrowseView: View {

    @StateObject
    private var viewModel: PagingLibraryViewModel<StarkfinBrowseLibrary>

    init(library: StarkfinBrowseLibrary) {
        self._viewModel = StateObject(wrappedValue: PagingLibraryViewModel(library: library))
    }

    var body: some View {
        viewModel.library.makeLibraryBody(viewModel: viewModel) {
            StarkfinPosterGrid(viewModel: viewModel, displayType: .portrait)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onFirstAppear {
            viewModel.refresh()
        }
        // A filter change reloads the grid from the first page, as upstream's `PagingLibraryView` does.
        .onChange(of: viewModel.environment) {
            viewModel.refreshForEnvironmentChange()
        }
    }
}
