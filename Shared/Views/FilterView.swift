//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct FilterView: View {

    @ObservedObject
    var viewModel: FilterViewModel

    @Router
    private var router

    let type: ItemFilterType

    #if os(iOS)
    // Starkfin for iOS: SelectorView copies the selection into its own state, so Reset
    // (a change from outside) never reached the ticks. Bumping resetCount recreates the selector.
    // Reset runs as an asynchronous action, so the bump waits for the filters to change. (NER-991)
    @State
    private var resetCount = 0
    @State
    private var resetPending = false
    #endif

    @ViewBuilder
    private func selector(group: ItemFilterType.Group) -> some View {
        let source = viewModel.allFilters[keyPath: group.keyPath]

        let selectionBinding: Binding<[AnyItemFilter]> = Binding {
            viewModel.currentFilters[keyPath: group.keyPath]
        } set: {
            group.setter($0, viewModel)
        }

        if source.isEmpty {
            Text(L10n.none)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            SelectorView(
                selection: selectionBinding,
                sources: source,
                type: group.selectorType
            )
            #if os(iOS)
            // Starkfin for iOS: recreate the selector after Reset (NER-991).
            .id(resetCount)
            #endif
        }
    }

    var body: some View {
        Form(systemImage: type.systemImage) {
            ForEach(type.group) { element in
                Section {
                    selector(group: element)
                } header: {
                    if type.group.count > 1 {
                        Text(element.displayTitle)
                    }
                }
            }
        }
        .navigationTitle(type.displayTitle)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton {
            router.dismiss()
        }
        .topBarTrailing {
            Button(L10n.reset) {
                viewModel.reset(filterType: type)
                #if os(iOS)
                // Starkfin for iOS: see resetCount (NER-991).
                resetPending = true
                #endif
            }
            .enabled(viewModel.isFilterSelected(type: type))
        }
        #if os(iOS)
        // Starkfin for iOS: recreate the selector once Reset has changed the filters (NER-991).
        .onChange(of: viewModel.currentFilters) {
            guard resetPending else { return }

            resetPending = false
            resetCount += 1
        }
        #endif
    }
}
