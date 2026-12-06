//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinEpisodesGroup.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Episodes, for a show or an episode's page (part 2 spec §3): a season picker, then the season's episodes as a
/// vertical list. Reuses upstream's `SeasonViewModelLibrary` (one `EpisodeLibrary` view model per season), as on the
/// Apple TV. The copied provider makes it. On a show's page with Seerr, the seasons the server doesn't have join the
/// picker, dimmed (part 3 spec §4b, R11; iOS only for now, NER-986).
struct StarkfinEpisodesGroup: ContentGroup {

    let id = "starkfin-detail-episodes"
    let provider: StarkfinItemDetailProvider
    let preferredSeasonID: String?
    let preferredEpisodeID: String?
    let viewModel: PagingLibraryViewModel<SeasonViewModelLibrary>

    var _shouldBeResolved: Bool {
        viewModel.elements.isNotEmpty
    }

    init(
        provider: StarkfinItemDetailProvider,
        series: BaseItemDto,
        preferredSeasonID: String?,
        preferredEpisodeID: String?
    ) {
        self.provider = provider
        self.preferredSeasonID = preferredSeasonID
        self.preferredEpisodeID = preferredEpisodeID
        self.viewModel = .init(library: SeasonViewModelLibrary(parent: series), pageSize: 100)
    }

    func body(with viewModel: PagingLibraryViewModel<SeasonViewModelLibrary>) -> some View {
        StarkfinEpisodesSection(
            provider: provider,
            seasons: viewModel,
            preferredSeasonID: preferredSeasonID
        )
    }
}

struct StarkfinEpisodesSection: View {

    private typealias Season = PagingLibraryViewModel<EpisodeLibrary>

    @ObservedObject
    var provider: StarkfinItemDetailProvider
    @ObservedObject
    var seasons: PagingLibraryViewModel<SeasonViewModelLibrary>

    let preferredSeasonID: String?

    @Environment(\.starkfinSeerr)
    private var seerr
    /// The page's Seerr view of the series (part 3 plan ruling P3). `nil` outside a detail page.
    @Environment(\.starkfinSeriesSeerr)
    private var seriesSeerr

    private var selectedSeason: Season? {
        provider.selectedSeason
    }

    /// The seasons Seerr lists that this series doesn't have (part 3 spec §4b). Empty without Seerr: Jellyfin alone
    /// can't say which seasons exist.
    private var missingSeasons: [SeerrMissingSeason] {
        seriesSeerr?.missingSeasons(jellyfinSeasonNumbers: seasons.elements.map(\.library.parent.indexNumber)) ?? []
    }

    /// The missing season shown in place of the episodes, while it's still missing.
    private var selectedMissing: SeerrMissingSeason? {
        guard let number = seriesSeerr?.selectedMissingSeason else { return nil }

        return missingSeasons.first { $0.number == number }
    }

    /// Request Season N's error alert (spec §3's wording, `SeerrErrorMessage`).
    private var requestError: Binding<Error?> {
        Binding {
            seriesSeerr?.actionError
        } set: { error in
            seriesSeerr?.actionError = error
        }
    }

    /// Keeps the provider's selection on a season of the current list. A page rebuild brings new view models with the
    /// same ids: keep the current one (already loaded) and reload it in place. An empty list never clears it.
    private func syncSelection() {
        let elements = Array(seasons.elements)

        guard elements.isNotEmpty else { return }

        // A missing season that has reached the server (part 3 spec §4b): show its episodes, and give back
        // "Mark season watched" (P7).
        if let number = seriesSeerr?.selectedMissingSeason,
           let arrived = elements.first(where: { $0.library.parent.indexNumber == number })
        {
            seriesSeerr?.selectedMissingSeason = nil
            provider.selectedSeason = arrived
        }

        if let current = selectedSeason, let match = elements.first(where: { $0.id == current.id }) {
            if match !== current {
                switch current.state {
                case .content:
                    current.background.refresh()
                case .error:
                    current.refresh()
                case .initial, .refreshing:
                    break
                }
            }
            return
        }

        provider.selectedSeason = elements.first { $0.id == preferredSeasonID } ?? elements.first
    }

    private func loadSelectedSeasonIfNeeded() {
        guard let selectedSeason, selectedSeason.state == .initial else { return }

        selectedSeason.refresh()
    }

    private func select(_ season: Season) {
        // A missing season's note gives way to this season's episodes (part 3 spec §4b).
        seriesSeerr?.selectedMissingSeason = nil

        // By id: after a rebuild the selection is an older view model of the same season.
        guard season.id != selectedSeason?.id else { return }

        provider.selectedSeason = season
    }

    private func seasonChip(_ season: Season) -> some View {
        let isSelected = selectedMissing == nil && season.id == selectedSeason?.id

        return Button(season.library.parent.displayTitle) {
            select(season)
        }
        .buttonStyle(StarkfinChipButtonStyle(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Dimmed, and never the default selection (spec §4b). VoiceOver reads "Season 3, not on the server" and its status.
    private func missingChip(_ season: SeerrMissingSeason) -> some View {
        let isSelected = selectedMissing?.number == season.number

        return Button(season.title) {
            seriesSeerr?.selectedMissingSeason = season.number
        }
        .buttonStyle(StarkfinChipButtonStyle(isSelected: isSelected, isDimmed: true))
        .accessibilityLabel(season.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The Jellyfin seasons in their order, with the missing ones among them by number (`SeerrMissingSeasons`).
    private var seasonPicker: some View {
        let elements = Array(seasons.elements)
        let missing = missingSeasons
        let slots = SeerrMissingSeasons.pickerSlots(
            jellyfinSeasonNumbers: elements.map(\.library.parent.indexNumber),
            missing: missing.map(\.number)
        )

        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(slots, id: \.self) { slot in
                    switch slot {
                    case let .jellyfin(index):
                        seasonChip(elements[index])

                    case let .missing(number):
                        if let season = missing.first(where: { $0.number == number }) {
                            missingChip(season)
                        }
                    }
                }
            }
            .padding(.horizontal, EdgeInsets.edgePadding)
        }
        .scrollIndicators(.hidden)
    }

    /// Request Season N, when the season can be requested and Seerr is on. One season's request at a time: while
    /// another season's is sending, there's no button (`requestSeason` would ignore it).
    private func requestAction(for season: SeerrMissingSeason) -> (() -> Void)? {
        guard season.canRequest, let seerr, let seriesSeerr,
              seriesSeerr.requestingSeason == nil || seriesSeerr.requestingSeason == season.number else { return nil }

        return {
            Task {
                await seriesSeerr.requestSeason(season.number, seerr: seerr)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.episodes)
                .font(.title3.weight(.semibold))
                .foregroundStyle(StarkfinTheme.text)
                .padding(.horizontal, EdgeInsets.edgePadding)
                .accessibilityAddTraits(.isHeader)

            // A show with one season still gets the picker when Seerr lists seasons it doesn't have (spec §4b).
            if seasons.elements.count > 1 || missingSeasons.isNotEmpty {
                seasonPicker
            }

            if let selectedMissing {
                StarkfinMissingSeasonNote(
                    season: selectedMissing,
                    isRequesting: seriesSeerr?.requestingSeason == selectedMissing.number,
                    request: requestAction(for: selectedMissing)
                )
            } else if let selectedSeason {
                StarkfinEpisodeList(season: selectedSeason)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: seasons.elements.map(ObjectIdentifier.init), initial: true) {
            syncSelection()
        }
        .onChange(of: selectedSeason.map(ObjectIdentifier.init), initial: true) {
            loadSelectedSeasonIfNeeded()
        }
        .errorMessage(requestError)
    }
}

/// What a season the server doesn't have shows in place of its episodes (part 3 spec §4b): "Season N isn't on the
/// server.", its Seerr status when it has one, and Request Season N when it can be requested (a declined season has
/// both, plan ruling P5). After a request the button gives way to the status.
private struct StarkfinMissingSeasonNote: View {

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize

    let season: SeerrMissingSeason
    let isRequesting: Bool
    let request: (() -> Void)?

    @ViewBuilder
    private var actions: some View {
        if let request {
            Button(action: request) {
                Label(isRequesting ? "Requesting…" : season.requestTitle, systemImage: "plus")
            }
            .labelStyle(StarkfinActionLabelStyle(shape: .pill, isProminent: true))
            .buttonStyle(StarkfinPressableButtonStyle())
            // At its own width beside the badge; at the accessibility sizes it has its own line and fits the screen
            // ("Request Season 4" was wider than an iPhone and pushed the page past both edges).
            .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
            .accessibilityLabel(isRequesting ? "Requesting" : season.requestTitle)
        }

        if let badge = season.badge {
            StarkfinStatusBadge(badge: badge, size: .regular)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(season.note)
                .font(.subheadline)
                .foregroundStyle(StarkfinTheme.dimText)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    actions
                }
            } else {
                // Side by side when they fit; at the largest standard sizes "Request Season N" and a status are wider
                // than an iPhone, and the status takes its own line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        actions
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        actions
                    }
                }
            }
        }
        .padding(.horizontal, EdgeInsets.edgePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One season's episodes. Loading and errors show in place (spec §4).
struct StarkfinEpisodeList: View {

    @ObservedObject
    var season: PagingLibraryViewModel<EpisodeLibrary>

    var body: some View {
        switch season.state {
        case .content:
            if season.elements.isEmpty {
                Text(L10n.noEpisodesAvailable)
                    .font(.subheadline)
                    .foregroundStyle(StarkfinTheme.dimText)
                    .padding(.horizontal, EdgeInsets.edgePadding)
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(season.elements.elements) { entry in
                        StarkfinEpisodeListRow(episode: entry.snapshot)
                            .onAppear {
                                if entry.id == season.elements.last?.id {
                                    season.getNextPage()
                                }
                            }
                    }
                }
                .padding(.horizontal, EdgeInsets.edgePadding)
            }

        case .error:
            StarkfinRowError(title: season.library.parent.displayTitle) {
                season.refresh()
            }

        case .initial, .refreshing:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }
}

/// An episode row (part 2 spec §3): thumbnail with its progress bar and watched tick, the title and runtime. Tapping
/// the row plays the episode; its "•••" makes it the show page's selected episode (NER-1063). Long press opens the card menu.
struct StarkfinEpisodeListRow: View {

    @Namespace
    private var namespace

    @PlayMedia
    private var playMedia

    @Router
    private var router

    /// Set on a detail page: "•••" picks the episode there (NER-1063).
    @Environment(\.starkfinSelectEpisode)
    private var selectEpisode
    /// The episode picked on the page, so its row is highlighted (NER-1063).
    @Environment(\.starkfinSelectedEpisodeID)
    private var selectedEpisodeID

    @SharedBaseItem
    private var episode: BaseItemDto

    init(episode: BaseItemDto) {
        self.episode = episode
    }

    private var isSelected: Bool {
        episode.id != nil && episode.id == selectedEpisodeID
    }

    private var timing: String? {
        episode.isUnaired ? episode.airDateLabel : HeroMetadataFormatter.runtime(ticks: episode.runTimeTicks)
    }

    private var playedPercentage: Double? {
        episode.userData?.playedPercentage
    }

    private var isPlayed: Bool {
        episode.userData?.isPlayed == true
    }

    /// The Apple TV's folded corner on an unwatched episode (its `PosterIndicatorsOverlay`), as `StarkfinCard` draws it.
    private var showsUnplayed: Bool {
        episode.canBePlayed &&
            !episode.isLiveStream &&
            episode.userData?.isPlayed == false &&
            (episode.userData?.playbackPositionTicks ?? 0) == 0
    }

    private var accessibilityText: String {
        let numbers = CardAccessibility.episodeDetail(
            seasonNumber: episode.parentIndexNumber,
            episodeNumber: episode.indexNumber,
            episodeTitle: nil
        )
        let detail = [numbers, timing].compactMap(\.self).joined(separator: ", ")

        return CardAccessibility.label(
            title: episode.displayTitle,
            kind: .episode,
            detail: detail,
            playedPercentage: playedPercentage,
            isPlayed: isPlayed
        )
    }

    private func play() {
        guard let intent = episode.getPlaybackIntent(userSession: nil) else { return }

        playMedia(intent: intent)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: play) {
                HStack(alignment: .top, spacing: 12) {
                    // `PosterImage` has no size of its own: a clear box at the card ratio sets it (as `StarkfinCard`).
                    Color.clear
                        .aspectRatio(PosterDisplayType.landscape.starkfinAspectRatio, contentMode: .fit)
                        .frame(width: 136)
                        .overlay {
                            PosterImage(item: episode, type: .landscape, size: .small)
                        }
                        .starkfinProgress(playedPercentage: playedPercentage, isPlayed: isPlayed, showsUnplayed: showsUnplayed)
                        .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius))
                        .matchedTransitionSource(id: "item", in: namespace)

                    VStack(alignment: .leading, spacing: 3) {
                        if let locator = episode.episodeLocator {
                            Text(locator)
                                .font(.caption)
                                .foregroundStyle(StarkfinTheme.dimText)
                        }

                        Text(episode.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(StarkfinTheme.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let timing {
                            Text(timing)
                                .font(.caption)
                                .foregroundStyle(StarkfinTheme.dimText)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: accessibilityText))
            }
            .buttonStyle(StarkfinPressableButtonStyle())
            .accessibilityHint("Plays the episode.")
            .contextMenu {
                StarkfinItemContextMenu(item: episode)
            }

            Button {
                if let selectEpisode {
                    selectEpisode(episode)
                } else {
                    router.route(to: .item(item: episode), in: namespace)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StarkfinPressableButtonStyle())
            .accessibilityLabel("Episode details")
            .accessibilityHint("Shows this episode at the top of the page.")
        }
        .padding(isSelected ? 6 : 0)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius + 4)
                    .fill(StarkfinTheme.surface.opacity(0.5))
                    .overlay {
                        RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius + 4)
                            .strokeBorder(StarkfinTheme.accent, lineWidth: 2)
                    }
            }
        }
        .padding(isSelected ? -6 : 0)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
