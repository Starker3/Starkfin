//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

/// The detail page's hero: always first, never hidden.
struct StarkfinDetailHeroGroup: ContentGroup {

    let id = "starkfin-detail-hero"
    let provider: StarkfinItemDetailProvider

    func body(with viewModel: Empty) -> some View {
        StarkfinDetailHeroView(provider: provider, base: provider.base)
    }
}

/// Spec 5.4 hero: full-bleed backdrop fading into the background gradient, the logo (or title),
/// one details line ending in "Ends at", a 3-line overview and the action buttons.
struct StarkfinDetailHeroView: View {

    private enum Layout {
        static let heightFraction: CGFloat = 0.86
        static let backdropMaxWidth: CGFloat = 1280
        static let logoMaxWidth: CGFloat = 600
        static let logoMaxHeight: CGFloat = 150
        static let textMaxWidth: CGFloat = 1100
    }

    /// Only passed on to the actions; the hero itself renders `base`.
    let provider: StarkfinItemDetailProvider
    @ObservedObject
    var base: ItemContentGroupProvider

    private var item: BaseItemDto {
        base.item
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            logo

            TimelineView(.everyMinute) { context in
                let line = HeroMetadataFormatter.line(for: metadata(at: context.date))
                if line.isNotEmpty {
                    Text(line)
                        .font(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(StarkfinTheme.dimText)
                        .lineLimit(1)
                }
            }

            if let overview = item.overview, overview.isNotEmpty {
                Text(overview)
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(3)
                    .frame(maxWidth: Layout.textMaxWidth, alignment: .leading)
            }

            StarkfinDetailActions(provider: provider, base: base)
                .padding(.top, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .edgePadding(.horizontal)
        .containerRelativeFrame(.vertical) { height, _ in
            height * Layout.heightFraction
        }
        .background(alignment: .top) {
            backdrop
        }
    }

    /// The hero's details line; "Ends at" uses the item's own runtime and resume position.
    private func metadata(at date: Date) -> HeroMetadata {
        var metadata = HeroMetadata(item: item)
        metadata.endsAt = EndsAtFormatter.label(
            now: date,
            runtimeTicks: item.runTimeTicks,
            playbackPositionTicks: item.userData?.playbackPositionTicks
        )
        return metadata
    }

    private var logo: some View {
        ImageView(logoSource)
            .placeholder { _ in
                Color.clear
            }
            .failure {
                // Spec 6: a missing logo falls back to the title text.
                Text(title)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(2)
            }
            // `ImageView` keeps its sources from init; the full item may bring the logo later.
            .id(logoSource)
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: Layout.logoMaxWidth, maxHeight: Layout.logoMaxHeight, alignment: .bottomLeading)
    }

    private var backdrop: some View {
        StarkfinHeroBackdrop(sources: backdropSources)
    }

    private var title: String {
        item.type == .episode ? item.seriesName ?? item.displayTitle : item.displayTitle
    }

    /// Display-size backdrop, 1280pt like the Home hero (A10X decode budget). Episodes prefer their series' art.
    private var backdropSources: [ImageSource] {
        let options = ImageSourceOptions(maxWidth: Layout.backdropMaxWidth)
        let own = item.imageSource(.backdrop, itemID: item.id, environment: options)
        let parent = item.imageSource(
            .backdrop,
            itemID: item.parentBackdropItemID,
            tag: item.parentBackdropImageTags?.first,
            environment: options
        )
        let thumb = item.imageSource(.thumb, itemID: item.id, environment: options)

        let ordered = item.type == .episode ? [parent, own, thumb] : [own, parent, thumb]
        return ordered.compactMap(\.self)
    }

    /// Display-size logo. Episodes show their series' logo.
    private var logoSource: ImageSource? {
        let options = ImageSourceOptions(maxWidth: Layout.logoMaxWidth, maxHeight: Layout.logoMaxHeight)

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
}
