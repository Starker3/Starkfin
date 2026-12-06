//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Components/PosterIndicators/PosterIndicatorsOverlay.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

/// Card widths on iOS: about three posters across a phone held upright; more on an iPad.
extension PosterDisplayType {

    /// The ratios `posterAspectRatio` uses.
    var starkfinAspectRatio: CGFloat {
        switch self {
        case .landscape: 1.77
        case .portrait: 2 / 3
        case .square: 1
        }
    }
}

enum StarkfinCardSize {

    static func width(for displayType: PosterDisplayType, sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        let isRegular = sizeClass == .regular

        switch displayType {
        case .landscape:
            return isRegular ? 300 : 236
        case .portrait, .square:
            return isRegular ? 150 : 116
        }
    }
}

extension View {

    /// A card's progress bar inside its image, and a tick once watched (part 2 spec §1).
    /// `showsUnplayed` draws the Apple TV's folded corner on an unwatched title.
    func starkfinProgress(playedPercentage: Double?, isPlayed: Bool, showsUnplayed: Bool = false) -> some View {
        overlay(alignment: .bottom) {
            if !isPlayed, let playedPercentage, playedPercentage > 0 {
                ProgressView(value: min(playedPercentage, 100), total: 100)
                    .progressViewStyle(.linear)
                    .tint(StarkfinTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isPlayed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.subheadline)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, StarkfinTheme.accent)
                    .padding(6)
                    .accessibilityHidden(true)
            } else if showsUnplayed {
                // The Apple TV's marker (`UnplayedIndicator`): the card's top right corner, in the accent colour.
                UnplayedIndicator(count: nil)
                    .frame(height: 25)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A Starkfin card on iOS (part 2 spec §1 and §4): the image in the Apple TV's card shape, with a progress bar inside
/// it and a tick once watched, then the title and subtitle. Episode and season cards are named by their show where
/// `\.starkfinEpisodeCardLabels` is on (Home and For You, as on the Apple TV). Long press opens the Apple TV's card
/// menu (`StarkfinItemContextMenu`). Swiftfin's own pages keep upstream's `PosterButton`.
struct StarkfinCard<Item: Poster>: View {

    @Environment(\.starkfinEpisodeCardLabels)
    private var episodeCardLabels

    @Namespace
    private var namespace

    @SharedPoster
    private var item: Item

    private let displayType: PosterDisplayType
    private let action: (Namespace.ID) -> Void

    init(item: Item, displayType: PosterDisplayType, action: @escaping (Namespace.ID) -> Void) {
        self.item = item
        self.displayType = displayType
        self.action = action
    }

    /// The Jellyfin item behind the card, when it is one; people aren't.
    private var baseItem: BaseItemDto? {
        StarkfinPosterPlay.item(from: item)
    }

    private var episodeLabel: EpisodeCardLabel? {
        guard episodeCardLabels else { return nil }

        return baseItem?.starkfinEpisodeCardLabel
    }

    private var title: String {
        episodeLabel?.title ?? item.displayTitle
    }

    private var subtitle: String? {
        if let episodeLabel {
            return episodeLabel.subtitle
        }
        return item.subtitle
    }

    private var playedPercentage: Double? {
        baseItem?.userData?.playedPercentage
    }

    private var isPlayed: Bool {
        baseItem?.userData?.isPlayed == true
    }

    /// As `PosterIndicatorsOverlay`: playable, not live, not watched and not part way through.
    private var showsUnplayed: Bool {
        guard let baseItem else { return false }

        return baseItem.canBePlayed &&
            !baseItem.isLiveStream &&
            baseItem.userData?.isPlayed == false &&
            (baseItem.userData?.playbackPositionTicks ?? 0) == 0
    }

    private var radius: CGFloat {
        displayType == .landscape ? StarkfinTheme.largeCardRadius : StarkfinTheme.cardRadius
    }

    /// Title, kind and progress (`CardAccessibility`). An episode is read by its show, then its numbers and title.
    private var accessibilityText: String {
        let kind: CardAccessibility.Kind = item is BaseItemPerson
            ? .person
            : CardAccessibility.Kind(itemType: baseItem?.type?.rawValue)
        let showName = baseItem?.seriesName

        let spokenTitle: String = switch baseItem?.type {
        case .episode?, .season?:
            showName ?? item.displayTitle
        default:
            item.displayTitle
        }

        let detail: String? = switch baseItem?.type {
        case .episode?:
            CardAccessibility.episodeDetail(
                seasonNumber: baseItem?.parentIndexNumber,
                episodeNumber: baseItem?.indexNumber,
                episodeTitle: showName == nil ? nil : baseItem?.name
            )

        case .season?:
            showName == nil ? nil : baseItem?.name

        default:
            // A person's role.
            baseItem == nil ? item.subtitle : nil
        }

        return CardAccessibility.label(
            title: spokenTitle,
            kind: kind,
            detail: detail,
            playedPercentage: playedPercentage,
            isPlayed: isPlayed
        )
    }

    private var image: some View {
        // The image fills its aspect ratio, which can overshoot the card's width where the height is open (Search's
        // rows): a clear box with the ratio sets the size, and the image fills exactly that.
        Color.clear
            .aspectRatio(displayType.starkfinAspectRatio, contentMode: .fit)
            .overlay {
                PosterImage(item: item, type: displayType, size: .medium)
            }
            .starkfinProgress(playedPercentage: playedPercentage, isPlayed: isPlayed, showsUnplayed: showsUnplayed)
            .starkfinPosterTypeBadge(for: item)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            // A picture of another shape (a landscape still on a portrait card) fills past the card. Clipping only
            // hides that part: without this shape it still took taps meant for the cards beside it, and VoiceOver's
            // frame spread over them.
            .contentShape([.interaction, .accessibility], RoundedRectangle(cornerRadius: radius))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: radius))
            .matchedTransitionSource(id: "item", in: namespace)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(StarkfinTheme.text)
                // Two lines as on the Apple TV; the space is kept so a row's cards are even.
                .lineLimit(2, reservesSpace: true)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(StarkfinTheme.dimText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var button: some View {
        Button {
            action(namespace)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                image
                labels
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityText))
        }
        .buttonStyle(StarkfinPressableButtonStyle())
    }

    var body: some View {
        if let baseItem {
            button
                .contextMenu {
                    StarkfinItemContextMenu(item: baseItem)
                } preview: {
                    PosterImage(item: item, type: displayType, size: .medium)
                        .frame(width: displayType == .landscape ? 320 : 200)
                        .clipShape(RoundedRectangle(cornerRadius: radius))
                }
        } else {
            button
        }
    }
}
