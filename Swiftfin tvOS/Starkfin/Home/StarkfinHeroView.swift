//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

/// Home hero (spec 5.2): the backdrop, logo (or title), one line of details and a 2-line overview
/// of the focused item, or of the default item before anything is focused.
/// Gradients only, no blur; images requested at display size (A10X).
struct StarkfinHeroView: View {

    /// Equal when the item and the image URLs are, so a blur hash arriving with the full item
    /// doesn't cross-fade and reload the same image.
    private struct Backdrop: Hashable {
        let itemID: String
        let sources: [ImageSource]

        static func == (lhs: Backdrop, rhs: Backdrop) -> Bool {
            lhs.itemID == rhs.itemID && lhs.sources.map(\.url) == rhs.sources.map(\.url)
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(itemID)
            hasher.combine(sources.map(\.url))
        }
    }

    private enum Layout {
        static let backdropFraction: CGFloat = 0.85
        static let fallbackScreenHeight: CGFloat = 1080
        static let backdropMaxWidth: CGFloat = 1280
        static let logoMaxWidth: CGFloat = 600
        static let logoMaxHeight: CGFloat = 150
        /// Above a portrait row the hero is shorter; a smaller logo keeps it clear of the top edge.
        static let compactLogoMaxHeight: CGFloat = 120
        static let textMaxWidth: CGFloat = 1000
    }

    @Environment(\.frameForParentView)
    private var frameForParentView

    @ObservedObject
    var candidates: StarkfinHeroCandidates

    /// Scrolls Home back to the top, so the whole hero shows.
    let scrollToTop: () -> Void

    @StateObject
    private var details = StarkfinHeroDetails()

    @State
    private var settledItem: BaseItemDto?
    @State
    private var isOnScreen = false
    @State
    private var isScrollVisible = true

    private var screenHeight: CGFloat {
        let height = frameForParentView[.scrollView, default: .zero].frame.height
        return height > 0 ? height : Layout.fallbackScreenHeight
    }

    /// The last item focus settled on (kept when focus moves to the sidebar, to avoid flicker);
    /// before anything is focused, the default item.
    private func displayedItem(defaultItem: BaseItemDto?) -> BaseItemDto? {
        guard let item = settledItem ?? defaultItem else { return nil }

        return details.fullItem(for: item) ?? item
    }

    private func backdropValue(for item: BaseItemDto?) -> Backdrop? {
        guard let item, let id = item.id else { return nil }

        return Backdrop(itemID: id, sources: backdropSources(for: item))
    }

    var body: some View {
        let defaultItem = candidates.defaultItem
        let displayedItem = displayedItem(defaultItem: defaultItem)
        // Hero and a focused first row fit on one screen, so the top of the hero never scrolls away.
        let isCompact = candidates.isFirstRowPortrait
        let heightFraction = CGFloat(HeroSelection.heightFraction(firstRowIsPortrait: isCompact))

        ZStack(alignment: .bottomLeading) {
            if let item = displayedItem {
                info(for: item, isCompact: isCompact)
                    .id(item.id)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .frame(height: screenHeight * heightFraction, alignment: .bottomLeading)
        .background(alignment: .top) {
            backdrop(backdropValue(for: displayedItem))
        }
        .background {
            // Focus is read in this zero-size child, so D-pad moves don't re-run the hero body;
            // it only updates when `settledItem` changes after the debounce.
            HeroFocusTracker(
                isOnScreen: isOnScreen,
                isScrollVisible: isScrollVisible,
                firstRowID: candidates.firstRowID,
                details: details,
                settledItem: $settledItem,
                scrollToTop: scrollToTop
            )
        }
        .animation(.easeInOut(duration: 0.3), value: displayedItem?.id)
        .animation(.easeInOut(duration: 0.3), value: isCompact)
        .onAppear {
            isOnScreen = true
        }
        .onDisappear {
            isOnScreen = false
        }
        // Any sliver of the hero on screen counts: it keeps following focus while partly visible.
        .onScrollVisibilityChange(threshold: 0.01) { isVisible in
            isScrollVisible = isVisible
        }
        .task(id: defaultItem?.id) {
            guard let item = defaultItem else { return }

            await details.load(item)
        }
    }

    private func info(for item: BaseItemDto, isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            logo(for: item, maxHeight: isCompact ? Layout.compactLogoMaxHeight : Layout.logoMaxHeight)

            let line = HeroMetadataFormatter.line(for: HeroMetadata(item: item))
            if !line.isEmpty {
                Text(line)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(StarkfinTheme.dimText)
                    .lineLimit(1)
            }

            Text(item.overview ?? "")
                .font(.callout)
                .foregroundStyle(StarkfinTheme.text)
                .lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: Layout.textMaxWidth, alignment: .leading)
        .edgePadding(.horizontal)
        .padding(.bottom, 20)
    }

    private func logo(for item: BaseItemDto, maxHeight: CGFloat) -> some View {
        let source = logoSource(for: item, maxHeight: maxHeight)

        return ImageView(source)
            .placeholder { _ in
                Color.clear
            }
            .failure {
                Text(title(for: item))
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(2)
            }
            // `ImageView` keeps its sources from init. The row's partial item can lack the logo
            // tag that the full item brings (same item id), so rebuild when the source changes.
            .id(source)
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: Layout.logoMaxWidth, maxHeight: maxHeight, alignment: .bottomLeading)
    }

    private func backdrop(_ value: Backdrop?) -> some View {
        FadeContentTransitionView(item: value) { backdrop in
            ImageView(backdrop?.sources ?? [])
                .placeholder { _ in
                    Color.clear
                }
                .failure {
                    // Spec 6: a failed backdrop falls back to the background gradient.
                    Color.clear
                }
                .aspectRatio(contentMode: .fill)
        }
        .frame(maxWidth: .infinity)
        .frame(height: screenHeight * Layout.backdropFraction)
        .clipped()
        .overlay {
            // Keeps the text readable over bright art.
            LinearGradient(
                stops: [
                    .init(color: StarkfinTheme.backgroundBottom.opacity(0.85), location: 0),
                    .init(color: StarkfinTheme.backgroundBottom.opacity(0), location: 0.6),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .overlay {
            // ElegantFin hero fade: the art dissolves into the app background. An opaque overlay
            // rather than a mask, so no offscreen pass on A10X.
            LinearGradient(
                stops: [
                    .init(color: StarkfinTheme.backgroundBottom.opacity(0), location: 0.5),
                    .init(color: StarkfinTheme.backgroundBottom, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }

    private func backdropSources(for item: BaseItemDto) -> [ImageSource] {
        let options = ImageSourceOptions(maxWidth: Layout.backdropMaxWidth)
        let own = item.imageSource(.backdrop, itemID: item.id, environment: options)
        let parent = item.imageSource(
            .backdrop,
            itemID: item.parentBackdropItemID,
            tag: item.parentBackdropImageTags?.first,
            environment: options
        )
        let thumb = item.imageSource(.thumb, itemID: item.id, environment: options)

        // Episodes rarely have their own backdrop, so prefer the series art.
        let ordered = item.type == .episode ? [parent, own, thumb] : [own, parent, thumb]
        return ordered.compactMap(\.self)
    }

    private func logoSource(for item: BaseItemDto, maxHeight: CGFloat) -> ImageSource? {
        let options = ImageSourceOptions(maxWidth: Layout.logoMaxWidth, maxHeight: maxHeight)

        if item.type == .episode {
            return item.imageSource(
                .logo,
                itemID: item.parentLogoItemID,
                tag: item.parentLogoImageTag,
                environment: options
            )
        }

        return item.imageSource(.logo, itemID: item.id, environment: options)
    }

    private func title(for item: BaseItemDto) -> String {
        item.type == .episode ? item.seriesName ?? item.displayTitle : item.displayTitle
    }
}

/// Zero-size view that owns the `@FocusedValue` reads and the focus debounce for the hero, so
/// focus changes invalidate only this view.
///
/// The hero follows focus while it is at least partly on screen, or while the first row below it
/// is focused; it ignores focus while Home is hidden or the hero is scrolled fully away, so
/// nothing loads for it. Focus entering the first row scrolls Home back to the top.
private struct HeroFocusTracker: View {

    private struct FocusKey: Equatable {
        let itemID: String?
        let isActive: Bool
    }

    @FocusedValue(\.focusedPoster)
    private var focusedPoster
    @FocusedValue(\.starkfinHomeRowID)
    private var focusedRowID

    let isOnScreen: Bool
    let isScrollVisible: Bool
    let firstRowID: String?
    let details: StarkfinHeroDetails

    @Binding
    var settledItem: BaseItemDto?

    let scrollToTop: () -> Void

    private var isFirstRowFocused: Bool {
        focusedRowID != nil && focusedRowID == firstRowID
    }

    private var isActive: Bool {
        isOnScreen && (isScrollVisible || isFirstRowFocused)
    }

    private var focusedItem: BaseItemDto? {
        (focusedPoster?._poster as? ItemEntry)?.snapshot
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: isFirstRowFocused) { _, isFocused in
                guard isFocused, isOnScreen else { return }

                // After the focus engine's own scroll for this move, which only reveals the row.
                DispatchQueue.main.async {
                    scrollToTop()
                }
            }
            .task(id: FocusKey(itemID: focusedItem?.id, isActive: isActive)) {
                guard isActive, let item = focusedItem else { return }

                try? await Task.sleep(for: HeroSelection.focusDebounce)
                guard !Task.isCancelled else { return }

                settledItem = item
                await details.load(item)
            }
    }
}

extension HeroMetadata {

    /// Maps a Jellyfin item to plain values for `HeroMetadataFormatter` (StarkfinKit has no JellyfinAPI).
    init(item: BaseItemDto) {
        let kind: Kind = switch item.type {
        case .movie?:
            .movie
        case .series?:
            .series
        case .episode?:
            .episode
        default:
            .other
        }

        self.init(
            kind: kind,
            year: item.productionYear,
            runtimeTicks: item.runTimeTicks,
            seasonCount: item.childCount,
            officialRating: item.officialRating,
            communityRating: item.communityRating.map { Double($0) },
            criticRating: item.criticRating.map { Double($0) },
            seasonNumber: item.parentIndexNumber,
            episodeNumber: item.indexNumber,
            episodeTitle: item.name
        )
    }
}
