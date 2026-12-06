//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

extension EnvironmentValues {

    /// Row titles open the row's full list (part 2 spec §1, Home only; plan ruling R12). The Apple TV drops that
    /// button only because it's an extra focus stop, so the copied providers keep turning it off.
    @Entry
    var starkfinRowTitlesOpenLists: Bool = false
}

/// A content group drawn as a Starkfin row on iOS (plan ruling R1). Upstream's `PosterGroup` conforms here, in the iOS
/// target only, so the copied providers keep making `PosterGroup`s while Starkfin's pages draw them with Starkfin cards.
/// tvOS never compiles this file.
@MainActor
protocol StarkfinRowRepresentable {

    var starkfinRow: AnyView { get }

    /// The row's fetch failed and it has nothing to show, so it shows Retry (part 2 spec §4). A page whose rows all
    /// failed shows them with Retry instead of "No results" (`StarkfinGroupPage`).
    var starkfinRowFailed: Bool { get }
}

extension PosterGroup: StarkfinRowRepresentable {

    var starkfinRow: AnyView {
        StarkfinPosterRow(group: self)
            .eraseToAnyView()
    }

    var starkfinRowFailed: Bool {
        viewModel.state == .error && viewModel.elements.isEmpty
    }
}

/// A row's title: a button with a chevron when it opens the full list, plain text otherwise.
struct StarkfinRowTitle: View {

    let title: String
    let action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) {
                HStack(spacing: 4) {
                    // Up to three lines at large text sizes, so "Recently Added in Movies" and "… in Shows" stay apart.
                    Text(title)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)

                    Image(systemName: "chevron.forward")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(StarkfinTheme.dimText)
                        .accessibilityHidden(true)
                }
                .font(.title3.weight(.semibold))
                .foregroundStyle(StarkfinTheme.text)
            }
            .buttonStyle(StarkfinPressableButtonStyle())
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint("Shows the whole list")
        } else {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(StarkfinTheme.text)
                .lineLimit(3)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// A titled row of Starkfin cards that scrolls sideways (part 2 spec §1).
struct StarkfinCardRow<Element: LibraryElement & Poster>: View {

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass

    @Router
    private var router
    @Environment(\.starkfinDidOpenSearchResult)
    private var didOpenSearchResult

    let title: String
    let elements: [Element]
    let displayType: PosterDisplayType
    let openFullList: (() -> Void)?
    /// A short, mixed row (Search's combined row) measures all its cards, so one card's subtitle isn't clipped to
    /// the height of its neighbours (NER-984). Long rows stay lazy.
    var isShort = false

    private var cards: some View {
        ForEach(elements) { element in
            StarkfinCard(item: element, displayType: displayType) { namespace in
                didOpenSearchResult?()
                element.libraryDidSelectElement(router: router, in: namespace)
            }
            .frame(width: StarkfinCardSize.width(for: displayType, sizeClass: horizontalSizeClass))
            // The card's height comes from its width, not from the row's: Search's rows were handed a
            // height that shrank the posters and clipped the titles.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StarkfinRowTitle(title: title, action: openFullList)
                .padding(.horizontal, EdgeInsets.edgePadding)

            ScrollView(.horizontal) {
                Group {
                    if isShort {
                        HStack(alignment: .top, spacing: 12) { cards }
                    } else {
                        LazyHStack(alignment: .top, spacing: 12) { cards }
                    }
                }
                .padding(.horizontal, EdgeInsets.edgePadding)
            }
            .scrollIndicators(.hidden)
            // The row is as tall as its cards (Search's rows were cut at the height of another row's cards).
            .fixedSize(horizontal: false, vertical: true)
            // Landscape cards prefer thumbnails, as upstream's rows do.
            .withViewContext(.isThumb)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Upstream's `PosterGroup` as a Starkfin row: its items as cards, nothing while empty, and Retry when its fetch
/// failed (part 2 spec §4).
struct StarkfinPosterRow<Library: PagingLibrary>: View where Library.Element: LibraryElement & Poster {

    @Environment(\.starkfinRowTitlesOpenLists)
    private var titlesOpenLists

    @Router
    private var router

    @ObservedObject
    private var viewModel: PagingLibraryViewModel<Library>

    private let group: PosterGroup<Library>

    init(group: PosterGroup<Library>) {
        self.group = group
        self._viewModel = ObservedObject(wrappedValue: group.viewModel)
    }

    private var opensFullList: Bool {
        group.environment.isHeaderButtonEnabled || titlesOpenLists
    }

    private func openFullList() {
        router.route(
            to: .starkfinFullList(
                library: viewModel.library,
                title: group.displayTitle,
                displayType: group.posterDisplayType
            )
        )
    }

    var body: some View {
        if viewModel.elements.isNotEmpty {
            StarkfinCardRow(
                title: group.displayTitle,
                elements: viewModel.elements.elements,
                displayType: group.posterDisplayType,
                openFullList: opensFullList ? openFullList : nil
            )
            .withViewContext(group.environment.viewContext)
        } else if viewModel.state == .error {
            StarkfinRowError(title: group.displayTitle) {
                viewModel.refresh()
            }
        }
    }
}
