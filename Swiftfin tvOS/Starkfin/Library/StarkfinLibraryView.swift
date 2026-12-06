//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// A library tab (spec 5.3): a For You | Browse chip header, the choice remembered per library.
struct StarkfinLibraryView: View {

    @AppStorage
    private var section: LibraryTabSection

    /// Kept in state so Browse filters survive switching sections.
    @State
    private var browseLibrary: StarkfinBrowseLibrary

    /// A section is mounted the first time it is opened and then kept mounted, so switching
    /// sections (or moving focus across the header) never tears it down or reloads it.
    @State
    private var hasOpenedForYou = false
    @State
    private var hasOpenedBrowse = false

    /// The header chip that holds focus; focus entering the header lands on the selected one.
    @FocusState
    private var focusedChip: LibraryTabSection?

    private let forYouProvider: StarkfinForYouProvider
    private let library: StarkfinLibrary

    init(library: StarkfinLibrary) {
        self.library = library
        self.forYouProvider = StarkfinForYouProvider(library: library)
        self._section = AppStorage(
            wrappedValue: LibraryTabSection.initial,
            LibraryTabSection.storageKey(libraryID: library.id)
        )
        self._browseLibrary = State(initialValue: StarkfinBrowseLibrary(library: library.item))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            // Each section loads only once it is first opened (spec 5.3); the inactive one stays
            // mounted but hidden and out of focus.
            ZStack(alignment: .topLeading) {
                if hasOpenedForYou || section == .forYou {
                    // Episode cards named by their show ("Bluey" over "S3:E10 · Magic").
                    ContentGroupView(provider: forYouProvider)
                        .environment(\.starkfinEpisodeCardLabels, true)
                        .starkfinSectionLayer(isSelected: section == .forYou)
                }

                if hasOpenedBrowse || section == .browse {
                    PagingLibraryView(library: browseLibrary)
                        .starkfinSectionLayer(isSelected: section == .browse)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        // The header already sits inside the tab's safe area; stop the children adding it again.
        .environment(\.tabSafeAreaInsets, .zero)
        .onChange(of: section, initial: true) { _, section in
            switch section {
            case .forYou:
                hasOpenedForYou = true
            case .browse:
                hasOpenedBrowse = true
            }
        }
    }

    private var header: some View {
        HStack(spacing: 48) {
            Text(library.summary.name)
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(StarkfinTheme.text)
                .lineLimit(1)

            // Two chips rather than a segmented Picker: tvOS's segmented control keeps Left at its
            // first segment, so focus couldn't reach the sidebar from the header.
            HStack(spacing: 20) {
                ForEach(LibraryTabSection.allCases) { option in
                    Button(option.title) {
                        section = option
                    }
                    .buttonStyle(StarkfinChipButtonStyle(isSelected: section == option))
                    .accessibilityAddTraits(section == option ? .isSelected : [])
                    .focused($focusedChip, equals: option)
                }
            }

            Spacer(minLength: 0)
        }
        .edgePadding(.horizontal)
        .padding(.bottom, 10)
        .focusSection()
        // Up from the content (or Right from the sidebar) lands on the selected chip, not the
        // nearest one.
        .defaultFocus($focusedChip, section, priority: .userInitiated)
    }
}

private extension View {

    /// Hides an inactive library section without unmounting it, and removes it from focus.
    func starkfinSectionLayer(isSelected: Bool) -> some View {
        opacity(isSelected ? 1 : 0)
            .disabled(!isSelected)
            .accessibilityHidden(!isSelected)
    }
}
