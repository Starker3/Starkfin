//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinDetailHero.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

/// The detail page's hero: always first, never hidden. The copied provider makes it.
struct StarkfinDetailHeroGroup: ContentGroup {

    let id = "starkfin-detail-hero"
    let provider: StarkfinItemDetailProvider

    func body(with viewModel: Empty) -> some View {
        StarkfinDetailHeroView(provider: provider, base: provider.base)
    }
}

/// The detail page's hero (part 2 spec §3), laid out as the Home hero (`StarkfinHomeHero`, owner 18 Nov): the logo
/// (or title), one line of details ending in "Ends at", a 3-line overview that expands when tapped, then the actions.
///
/// Movies, shows and episodes all get this hero; an episode shows its show's backdrop first (`StarkfinHeroArt`).
///
/// - iPhone (compact width): the backdrop at the full width and exactly 16:9, starting below the status bar and the
///   Dynamic Island (owner 18 Nov), with the text and actions below it.
/// - iPad (regular width): the Apple TV's layout. The picture sits on the right, fading in from the left under a dark
///   scrim, with the text and actions in a column on the left. The actions keep a normal width, as on the Apple TV.
struct StarkfinDetailHeroView: View {

    private enum Layout {
        /// iPad: the picture's share of the width, and the text column's, as in the Home hero. A wider column puts
        /// the overview over the brighter part of the picture.
        static let wideBackdropFraction: CGFloat = 0.85
        static let wideTextFraction: CGFloat = 0.4
        /// iPad: how far in from the picture's left edge it fades in, and the dark scrim reaches, as on Home.
        static let wideLeadingFade: CGFloat = 0.55
        static let wideLeadingScrim: CGFloat = 0.75
    }

    /// iPad: the action row's widest, so Play is a normal pill rather than the column's width (as on the Apple TV).
    @ScaledMetric(relativeTo: .body)
    private var wideActionsMaxWidth: CGFloat = 400

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    /// iPhone: the picture starts below the status bar and the Dynamic Island.
    @Environment(\.starkfinStatusBarInset)
    private var statusBarInset

    @State
    private var isOverviewExpanded = false

    /// Only passed on to the actions; the hero itself shows `base`.
    let provider: StarkfinItemDetailProvider
    @ObservedObject
    var base: ItemContentGroupProvider

    /// What the hero shows: the episode picked from the Episodes list when there is one, else the page's item. An
    /// episode gets the same hero as its own page, with its title, number and overview (NER-1063).
    private var item: BaseItemDto {
        base.selectedEpisode ?? base.item
    }

    /// The iPad's layout: a regular width (an iPad, not in a narrow Split View). The iPhone is portrait-only.
    private var isWide: Bool {
        horizontalSizeClass == .regular
    }

    /// The details line, ending in "Ends at" from the item's own runtime and resume position, as on the Apple TV.
    private func metadata(at date: Date) -> HeroMetadata {
        var metadata = HeroMetadata(item: item)
        metadata.endsAt = EndsAtFormatter.label(
            now: date,
            runtimeTicks: item.runTimeTicks,
            playbackPositionTicks: item.userData?.playbackPositionTicks
        )
        return metadata
    }

    private var detailsLine: some View {
        TimelineView(.everyMinute) { context in
            let line = HeroMetadataFormatter.line(for: metadata(at: context.date))
            if line.isNotEmpty {
                Text(line)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.dimText)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private var overview: some View {
        if let overview = item.overview, overview.isNotEmpty {
            Text(overview)
                .font(isWide ? .callout : .subheadline)
                .foregroundStyle(StarkfinTheme.text)
                .lineLimit(isOverviewExpanded ? nil : 3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isOverviewExpanded.toggle()
                    }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(isOverviewExpanded ? "Shows less." : "Shows the whole overview.")
        }
    }

    private var backdropSources: [ImageSource] {
        StarkfinHeroArt.backdropSources(for: item)
    }

    /// iPhone: the picture at the full width and 16:9, then the text and actions below it.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 0) {
            StarkfinHeroBackdrop(sources: backdropSources, bottomFade: 0.2)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .padding(.top, statusBarInset)
                .starkfinHeroTopReflection(sources: backdropSources, inset: statusBarInset)

            VStack(alignment: .leading, spacing: 10) {
                StarkfinHeroLogo(item: item, maxWidth: 260, maxHeight: 72)

                detailsLine

                overview

                StarkfinDetailActions(provider: provider, base: base)
                    .padding(.top, 6)
            }
            .padding(.horizontal, EdgeInsets.edgePadding)
            .padding(.top, 4)
        }
    }

    /// iPad: the picture on the right at 16:9, fading in from the left, with the text column over the fade. The hero
    /// is as tall as the picture, or as the text if that's taller (an open overview, large text sizes).
    private var wide: some View {
        ZStack(alignment: .bottomLeading) {
            // The picture's height, at its share of the width.
            Color.clear
                .aspectRatio(16.0 / 9.0 / Layout.wideBackdropFraction, contentMode: .fit)

            VStack(alignment: .leading, spacing: 12) {
                StarkfinHeroLogo(item: item, maxWidth: 360, maxHeight: 120, titleFont: .largeTitle)

                detailsLine

                overview

                StarkfinDetailActions(provider: provider, base: base)
                    .frame(maxWidth: wideActionsMaxWidth, alignment: .leading)
                    .padding(.top, 4)
            }
            .padding(.leading, EdgeInsets.edgePadding)
            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                width * Layout.wideTextFraction
            }
            .padding(.top, 60)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            StarkfinHeroBackdrop(
                sources: backdropSources,
                bottomFade: 0.3,
                leadingFade: Layout.wideLeadingFade,
                leadingScrim: Layout.wideLeadingScrim
            )
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .containerRelativeFrame(.horizontal, alignment: .trailing) { width, _ in
                width * Layout.wideBackdropFraction
            }
        }
    }

    var body: some View {
        Group {
            if isWide {
                wide
            } else {
                compact
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: StarkfinHeroArt.title(for: item)))
    }
}
