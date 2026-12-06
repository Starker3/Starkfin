//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import CollectionHStack
import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Episodes section (spec 5.4): a season picker and a row of episode thumbnails.
/// Reuses upstream's `SeasonViewModelLibrary` (one `EpisodeLibrary` view model per season). On a show's page with
/// Seerr, the seasons the server doesn't have join the picker, dimmed (NER-986, as iOS part 3 §4b).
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
            preferredSeasonID: preferredSeasonID,
            preferredEpisodeID: preferredEpisodeID
        )
    }
}

struct StarkfinEpisodesSection: View {

    private typealias Season = PagingLibraryViewModel<EpisodeLibrary>

    /// What holds focus in the picker and below it: a server season's chip, a missing season's chip (by number), or a
    /// missing season's Request Season N.
    private enum Chip: Hashable {
        case season(Season.ID)
        case missing(Int)
        case request(Int)
    }

    /// Focus must rest on a season this long before its episodes load (same as upstream). A missing season's note
    /// waits as long (NER-986, M1).
    private static let seasonFocusDebounce: Duration = .milliseconds(350)

    @FocusState
    private var focusedChip: Chip?

    @ObservedObject
    var provider: StarkfinItemDetailProvider
    @ObservedObject
    var seasons: PagingLibraryViewModel<SeasonViewModelLibrary>

    let preferredSeasonID: String?
    let preferredEpisodeID: String?

    @Environment(\.starkfinSeerr)
    private var seerr
    /// The page's Seerr view of the series (`StarkfinItemDetailView`). `nil` outside a detail page.
    @Environment(\.starkfinSeriesSeerr)
    private var seriesSeerr

    private var selectedSeason: Season? {
        provider.selectedSeason
    }

    /// The seasons Seerr lists that this series doesn't have (NER-986). Empty without Seerr: Jellyfin alone can't say
    /// which seasons exist.
    private var missingSeasons: [SeerrMissingSeason] {
        seriesSeerr?.missingSeasons(jellyfinSeasonNumbers: seasons.elements.map(\.library.parent.indexNumber)) ?? []
    }

    /// The missing season shown in place of the episodes, while it's still missing.
    private var selectedMissing: SeerrMissingSeason? {
        guard let number = seriesSeerr?.selectedMissingSeason else { return nil }

        return missingSeasons.first { $0.number == number }
    }

    /// The chip whose episodes or note are shown. Focus enters the picker there.
    private var shownChip: Chip? {
        if let selectedMissing {
            return .missing(selectedMissing.number)
        }
        return selectedSeason.map { .season($0.id) }
    }

    /// Request Season N's error alert, in the request page's words (`SeerrActionError`).
    private var requestError: Binding<Error?> {
        Binding {
            seriesSeerr?.actionError
        } set: { error in
            seriesSeerr?.actionError = error
        }
    }

    /// Keeps the provider's selection pointing at a season of the current list. A page rebuild
    /// brings new view models with the same ids: keep the current one (already loaded, so no
    /// spinner and no lost focus) and reload it in place. An empty list never clears the selection.
    private func syncSelection() {
        let elements = Array(seasons.elements)

        guard elements.isNotEmpty else { return }

        // A missing season that has reached the server: show its episodes (and give back Mark season watched), with
        // focus on its new chip if it was on the old one.
        if let number = seriesSeerr?.selectedMissingSeason,
           let arrived = elements.first(where: { $0.library.parent.indexNumber == number })
        {
            seriesSeerr?.selectedMissingSeason = nil
            provider.selectedSeason = arrived

            if focusedChip == .missing(number) || focusedChip == .request(number) {
                focusedChip = .season(arrived.id)
            }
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
        // A missing season's note gives way to this season's episodes.
        seriesSeerr?.selectedMissingSeason = nil

        // By id: after a rebuild the selection is an older view model of the same season.
        guard season.id != selectedSeason?.id else { return }

        provider.selectedSeason = season
    }

    /// Shows a chip's episodes, or a missing season's note. Request Season N shows nothing new.
    private func show(_ chip: Chip) {
        switch chip {
        case let .season(id):
            if let season = seasons.elements.first(where: { $0.id == id }) {
                select(season)
            }

        case let .missing(number):
            seriesSeerr?.selectedMissingSeason = number

        case .request:
            break
        }
    }

    /// Request Season N, when the season can be requested and Seerr is on. One season's request at a time: while
    /// another season's is sending, there's no button (`requestSeason` would ignore it).
    private func requestAction(for season: SeerrMissingSeason) -> (() -> Void)? {
        guard season.canRequest, let seerr, let seriesSeerr,
              seriesSeerr.requestingSeason == nil || seriesSeerr.requestingSeason == season.number else { return nil }

        return {
            Task {
                await seriesSeerr.requestSeason(season.number, seerr: seerr)

                // Sent: the button gives way to the status, so focus goes back to the season's chip rather than
                // wherever tvOS would move it. After an error the button stays, and so does focus.
                // This relies on nothing awaiting between `requestSeason` returning (the button goes) and the focus line.
                let isStillRequestable = missingSeasons.first { $0.number == season.number }?.canRequest == true
                if focusedChip == .request(season.number), !isStillRequestable {
                    focusedChip = .missing(season.number)
                }
            }
        }
    }

    /// Whether focus is on another chip of the picker than this missing season's. Its note stays until the pause shows
    /// the new chip's episodes or note, but its Request Season N mustn't be reachable by Down meanwhile: a press would
    /// request the season that's no longer chosen.
    private func isPickerFocusElsewhere(than number: Int) -> Bool {
        switch focusedChip {
        case .season, .missing:
            focusedChip != .missing(number)
        case .request, nil:
            false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text(L10n.episodes)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.text)
                .edgePadding(.horizontal)

            // A show with one season still gets the picker when Seerr lists seasons it doesn't have.
            if seasons.elements.count > 1 || missingSeasons.isNotEmpty {
                seasonPicker
            }

            if let selectedMissing {
                missingNote(selectedMissing)
            } else if let selectedSeason {
                StarkfinEpisodeRow(season: selectedSeason, preferredEpisodeID: preferredEpisodeID)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        .onChange(of: seasons.elements.map(ObjectIdentifier.init), initial: true) {
            syncSelection()
        }
        .onChange(of: selectedSeason.map(ObjectIdentifier.init), initial: true) {
            loadSelectedSeasonIfNeeded()
        }
        .task(id: focusedChip) {
            // Like the Apple TV app: resting on a season shows its episodes; on a missing season, its note (M1).
            guard let chip = focusedChip, chip != shownChip else { return }

            try? await Task.sleep(for: Self.seasonFocusDebounce)
            guard !Task.isCancelled, focusedChip == chip else { return }

            show(chip)
        }
        .errorMessage(requestError)
    }

    private func seasonChip(_ season: Season) -> some View {
        let isSelected = selectedMissing == nil && season.id == selectedSeason?.id

        return Button(season.library.parent.displayTitle) {
            select(season)
        }
        .buttonStyle(StarkfinChipButtonStyle(isSelected: isSelected))
        .focused($focusedChip, equals: .season(season.id))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Dimmed, and never the season a page opens on. Select shows its note at once, as a real chip's Select does.
    /// VoiceOver reads "Season 3, not on the server" and its status.
    private func missingChip(_ season: SeerrMissingSeason) -> some View {
        let isSelected = selectedMissing?.number == season.number

        return Button(season.title) {
            show(.missing(season.number))
        }
        .buttonStyle(StarkfinChipButtonStyle(isSelected: isSelected, isDimmed: true))
        .focused($focusedChip, equals: .missing(season.number))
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
            HStack(spacing: 20) {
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
            .edgePadding(.horizontal)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .focusSection()
        .defaultFocus($focusedChip, shownChip, priority: .userInitiated)
    }

    /// In place of the episodes (M1): "Season N isn't on the server.", its Seerr status when it has one, and Request
    /// Season N when it can be requested (a declined season has both, part 3 ruling P5). Full width and a focus section
    /// of its own, so Down from any chip reaches the button.
    private func missingNote(_ season: SeerrMissingSeason) -> some View {
        let isRequesting = seriesSeerr?.requestingSeason == season.number
        let request = requestAction(for: season)
        // Hidden but kept in the layout, so the note doesn't jump during the pause.
        let isRequestHidden = isPickerFocusElsewhere(than: season.number)

        return VStack(alignment: .leading, spacing: 20) {
            Text(season.note)
                .font(.callout)
                .foregroundStyle(StarkfinTheme.dimText)

            HStack(spacing: 28) {
                if let request {
                    Button(action: request) {
                        Label(isRequesting ? "Requesting…" : season.requestTitle, systemImage: "plus")
                    }
                    .labelStyle(
                        StarkfinActionLabelStyle(
                            shape: .pill,
                            isFocused: focusedChip == .request(season.number),
                            isProminent: true
                        )
                    )
                    .buttonStyle(StarkfinPressableButtonStyle())
                    .focused($focusedChip, equals: .request(season.number))
                    .accessibilityLabel(isRequesting ? "Requesting" : season.requestTitle)
                    .disabled(isRequestHidden)
                    .opacity(isRequestHidden ? 0 : 1)
                    .accessibilityHidden(isRequestHidden)
                }

                if let badge = season.badge {
                    StarkfinStatusBadge(badge: badge, size: .regular)
                }
            }
        }
        .edgePadding(.horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }
}

/// One season's episodes. Loading and errors are shown in place (spec 6: inline Try again).
struct StarkfinEpisodeRow: View {

    private static let cardsPerScreen: CGFloat = 4

    @ObservedObject
    var season: PagingLibraryViewModel<EpisodeLibrary>

    let preferredEpisodeID: String?

    private var initialEpisodeID: ItemEntry.ID? {
        season.elements.first { $0.itemID == preferredEpisodeID }?.id
    }

    var body: some View {
        switch season.state {
        case .content:
            if season.elements.isEmpty {
                message(L10n.noEpisodesAvailable)
            } else {
                CollectionHStack(
                    uniqueElements: season.elements.elements,
                    layout: .grid(columns: Self.cardsPerScreen, rows: 1, columnTrailingInset: 0)
                ) { entry in
                    StarkfinEpisodeCard(episode: entry.snapshot)
                }
                .initialElement(id: initialEpisodeID)
                .clipsToBounds(false)
                .insets(horizontal: EdgeInsets.edgePadding)
                .itemSpacing(EdgeInsets.itemSpacing)
                .scrollBehavior(.continuousLeadingEdge)
                .focusSection()
                .id(season.id)
            }

        case .error:
            VStack(alignment: .leading, spacing: 20) {
                message(season.error?.localizedDescription ?? L10n.unknownError)

                Button(L10n.retry) {
                    season.refresh()
                }
                .buttonStyle(StarkfinChipButtonStyle())
            }
            .edgePadding(.horizontal)

        case .initial, .refreshing:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 240)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(StarkfinTheme.dimText)
            .edgePadding(.horizontal)
    }
}

/// Episode card: the thumbnail plays the episode (resuming if started); the text below opens the
/// episode's page. Solid colours only, no glass (upstream's card uses glass when focused).
struct StarkfinEpisodeCard: View {

    private enum Part: Hashable {
        case artwork
        case details
    }

    @FocusState
    private var focusedPart: Part?

    @Namespace
    private var namespace

    @PlayMedia
    private var playMedia

    @Router
    private var router

    @SharedBaseItem
    var episode: BaseItemDto

    private var subtitle: String {
        if episode.isUnaired {
            return episode.airDateLabel ?? ""
        }
        return episode.overview ?? ""
    }

    private func play() {
        guard let intent = episode.getPlaybackIntent(userSession: nil) else { return }

        playMedia(intent: intent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: play) {
                PosterImage(item: episode, type: .landscape, size: .medium)
                    .posterAspectRatio(.landscape, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        PosterIndicatorsOverlay(item: episode, posterDisplayType: .landscape)
                    }
                    .starkfinFocusBorder()
                    .matchedTransitionSource(id: "item", in: namespace)
                    .hoverEffect(.highlight)
                    .accessibilityLabel(episode.displayTitle)
            }
            .buttonStyle(.borderless)
            .buttonBorderShape(.roundedRectangle)
            .focused($focusedPart, equals: .artwork)
            // Long press: Play, Mark watched and the rest, without moving to the page's buttons (NER-891).
            .contextMenu {
                StarkfinItemContextMenu(item: episode)
            } preview: {
                PosterImage(item: episode, type: .landscape, size: .medium)
                    .posterAspectRatio(.landscape, contentMode: .fit)
                    .frame(width: 480)
            }

            Button {
                router.route(to: .item(item: episode), in: namespace)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(episode.episodeLocator ?? .emptyDash)
                        .font(.caption)
                        .foregroundStyle(focusedPart == .details ? StarkfinTheme.text : StarkfinTheme.dimText)
                        .lineLimit(1)

                    Text(episode.displayTitle)
                        .font(.headline)
                        .foregroundStyle(StarkfinTheme.text)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(StarkfinTheme.dimText)
                        .lineLimit(2, reservesSpace: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    focusedPart == .details ? StarkfinTheme.surface : Color.clear,
                    in: RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                        .strokeBorder(Color.white, lineWidth: StarkfinFocusBorder.lineWidth)
                        .opacity(focusedPart == .details ? 1 : 0)
                }
            }
            .buttonStyle(StarkfinPressableButtonStyle())
            .focused($focusedPart, equals: .details)
        }
        .focusSection()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
