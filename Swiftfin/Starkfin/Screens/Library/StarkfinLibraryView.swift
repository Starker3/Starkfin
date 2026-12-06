//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Library/StarkfinLibraryView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// A library page on iOS (part 2 spec §2): a segmented For You | Browse switch, the choice remembered per library on
/// this device, as on the Apple TV. Each section loads the first time it's opened and then stays, so switching back
/// doesn't reload it.
struct StarkfinLibraryView: View {

    @AppStorage
    private var section: LibraryTabSection

    /// Kept in state so Browse's filters survive switching sections, as on the Apple TV.
    @State
    private var browseLibrary: StarkfinBrowseLibrary

    @State
    private var hasOpenedForYou = false
    @State
    private var hasOpenedBrowse = false

    private let forYouProvider: StarkfinForYouProvider
    private let library: StarkfinLibrary

    init(library: StarkfinLibrary) {
        self.library = library
        self.forYouProvider = StarkfinForYouProvider(library: library)
        self._browseLibrary = State(initialValue: StarkfinBrowseLibrary(library: library.item))
        self._section = AppStorage(
            wrappedValue: LibraryTabSection.initial,
            LibraryTabSection.storageKey(libraryID: library.id)
        )
    }

    private var browse: some View {
        StarkfinBrowseView(library: browseLibrary)
    }

    private var picker: some View {
        Picker("Section", selection: $section) {
            ForEach(LibraryTabSection.allCases) { option in
                Text(option.title)
                    .tag(option)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, EdgeInsets.edgePadding)
        .padding(.vertical, 8)
        .background(StarkfinTheme.backgroundTop)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if hasOpenedForYou || section == .forYou {
                // Episode cards named by their show, as on the Apple TV.
                StarkfinGroupPage(provider: forYouProvider)
                    .environment(\.starkfinEpisodeCardLabels, true)
                    .starkfinSectionLayer(isSelected: section == .forYou)
            }

            if hasOpenedBrowse || section == .browse {
                browse
                    .starkfinSectionLayer(isSelected: section == .browse)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            picker
        }
        .starkfinBackground()
        .navigationTitle(library.summary.name)
        .toolbarTitleDisplayMode(.inline)
        // Its own, as it's an iPad library tab and also pushed from the Libraries list (part 4 C4).
        .starkfinTVButton()
        .onChange(of: section, initial: true) { _, section in
            switch section {
            case .forYou:
                hasOpenedForYou = true
            case .browse:
                hasOpenedBrowse = true
            }
        }
    }
}

private extension View {

    /// Hides an inactive section without unmounting it, and from VoiceOver.
    func starkfinSectionLayer(isSelected: Bool) -> some View {
        opacity(isSelected ? 1 : 0)
            .disabled(!isSelected)
            .accessibilityHidden(!isSelected)
    }
}
