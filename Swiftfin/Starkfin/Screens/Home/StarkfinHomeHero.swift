//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Home/StarkfinHeroGroup.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin tvOS/Starkfin/Home/StarkfinHeroView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Combine
import JellyfinAPI
import SwiftUI

/// The Home hero on iOS (part 2 spec W4): up to six titles to swipe through, from Continue Watching and then the
/// newest additions (`HeroPicks`). The copied `StarkfinHomeProvider` makes it with the Apple TV's initialiser; removing
/// `hero,` from that provider's groups gives Home with no hero. Hidden when there's nothing to show.
struct StarkfinHeroGroup: ContentGroup {

    let id: String
    let viewModel: StarkfinHeroCandidates

    var _shouldBeResolved: Bool {
        viewModel.hasContent
    }

    init(
        id: String,
        resume: PagingLibraryViewModel<ResumeItemsLibrary>,
        latest: [PagingLibraryViewModel<LatestInLibrary>],
        rows: [StarkfinHomeRowReference]
    ) {
        self.id = id
        self.viewModel = StarkfinHeroCandidates(resume: resume, latest: latest, rows: rows)
    }

    func body(with viewModel: StarkfinHeroCandidates) -> some View {
        StarkfinHomeHero(candidates: viewModel)
            // The hero runs under the status bar (`StarkfinGroupPage`).
                .preference(key: ContentGroupCustomizationKey.self, value: .ignoreSafeAreaTop)
    }
}

/// A Home row as the provider hands it over. On iOS nothing tracks focus, so it is the row unchanged.
struct StarkfinHomeRowGroup<Base: ContentGroup>: ContentGroup {

    let base: Base

    var id: String {
        base.id
    }

    var viewModel: Base.ViewModel {
        base.viewModel
    }

    var _shouldBeResolved: Bool {
        base._shouldBeResolved
    }

    func body(with viewModel: Base.ViewModel) -> some View {
        base.body(with: viewModel)
    }
}

/// A wrapped `PosterGroup` is still drawn as a Starkfin row (`StarkfinGroupStack`).
extension StarkfinHomeRowGroup: StarkfinRowRepresentable where Base: StarkfinRowRepresentable {

    var starkfinRow: AnyView {
        base.starkfinRow
    }

    var starkfinRowFailed: Bool {
        base.starkfinRowFailed
    }
}

/// What the hero needs to know about a Home row: its id, whether it shows, whether it's a poster row, and when its
/// items change. The Apple TV's type, unchanged.
struct StarkfinHomeRowReference {

    let id: String
    let isPortrait: Bool
    let hasItems: @MainActor () -> Bool
    let changes: AnyPublisher<Void, Never>

    init(_ group: PosterGroup<some PagingLibrary>) {
        let viewModel = group.viewModel

        self.id = group.id
        self.isPortrait = group.posterDisplayType == .portrait
        self.hasItems = { viewModel.elements.isNotEmpty }
        self.changes = viewModel.objectWillChange.map { _ in }.eraseToAnyPublisher()
    }
}

/// The hero's titles, from rows the Home provider already loads. Refreshing is a no-op: the rows own these view
/// models and refresh them.
final class StarkfinHeroCandidates: ViewModel, WithRefresh {

    let resume: PagingLibraryViewModel<ResumeItemsLibrary>
    let latest: [PagingLibraryViewModel<LatestInLibrary>]
    let rows: [StarkfinHomeRowReference]

    init(
        resume: PagingLibraryViewModel<ResumeItemsLibrary>,
        latest: [PagingLibraryViewModel<LatestInLibrary>],
        rows: [StarkfinHomeRowReference]
    ) {
        self.resume = resume
        self.latest = latest
        self.rows = rows

        super.init()

        // `rows` holds every Home row, including the resume and latest rows.
        Publishers.MergeMany(rows.map(\.changes))
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    private static func candidate(_ item: BaseItemDto) -> HeroPickCandidate? {
        item.id.map { HeroPickCandidate(id: $0, seriesID: item.seriesID) }
    }

    /// The titles to swipe through, in order (`HeroPicks`).
    var items: [BaseItemDto] {
        let resumeItems = resume.elements.map(\.snapshot)
        let latestItems = latest.map { $0.elements.map(\.snapshot) }

        let ids = HeroPicks.pick(
            resume: resumeItems.compactMap(Self.candidate),
            latestByLibrary: latestItems.map { $0.compactMap(Self.candidate) }
        )

        let byID = Dictionary(
            (resumeItems + latestItems.flatMap(\.self)).compactMap { item in item.id.map { ($0, item) } },
            uniquingKeysWith: { first, _ in first }
        )
        return ids.compactMap { byID[$0] }
    }

    var hasContent: Bool {
        items.isNotEmpty
    }

    func refresh() {}

    func refresh() async {}
}

/// The swipeable hero: a page per title, page dots below. Each page is the whole hero (picture, text and buttons), so
/// the text always matches the picture. For VoiceOver it's one adjustable element (swipe up or down to move between
/// titles), with Play and Info as its actions and a double tap opening the title.
///
/// - iPhone (compact width): the backdrop at the full width and exactly 16:9, starting below the status bar and the
///   Dynamic Island, and the logo, details and buttons below it (owner 18 Nov, option A).
/// - iPad (regular width): the Apple TV's hero. The picture sits on the right, fading in from the left under a dark
///   scrim, with the logo, details, a 2-line overview and the buttons in a column on the left (owner 18 Nov, iPad
///   option A). As on the Apple
///   TV, the overview comes from the full item (`StarkfinHeroDetails`), since the rows don't ask for it.
struct StarkfinHomeHero: View {

    /// A title in the hero, with the id its page scrolls to.
    private struct Page: Identifiable {
        let id: String
        let item: BaseItemDto
    }

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass

    @PlayMedia
    private var playMedia
    @Router
    private var router
    @Environment(\.starkfinCompanion)
    private var companion

    @ObservedObject
    var candidates: StarkfinHeroCandidates

    @StateObject
    private var details = StarkfinHeroDetails()

    @State
    private var selectedID: String?
    @State
    private var isStartingPlayback = false

    /// The iPad's layout: a regular width (an iPad, not in a narrow Split View).
    private var isWide: Bool {
        horizontalSizeClass == .regular
    }

    private func pages(for items: [BaseItemDto]) -> [Page] {
        items.compactMap { item in item.id.map { Page(id: $0, item: item) } }
    }

    private func index(in pages: [Page]) -> Int {
        pages.firstIndex { $0.id == selectedID } ?? 0
    }

    private func selection(in pages: [Page]) -> Binding<String?> {
        Binding {
            selectedID ?? pages.first?.id
        } set: { id in
            if let id {
                selectedID = id
            }
        }
    }

    private func select(_ index: Int, in pages: [Page]) {
        guard pages.indices.contains(index) else { return }

        withAnimation {
            selectedID = pages[index].id
        }
    }

    /// On iPad, the full item once it's loaded (for the overview), as on the Apple TV.
    private func displayed(_ item: BaseItemDto) -> BaseItemDto {
        isWide ? details.fullItem(for: item) ?? item : item
    }

    private func playTitle(for item: BaseItemDto) -> String {
        let title = (item.userData?.playbackPositionTicks ?? 0) > 0 ? L10n.resume : L10n.play

        // "Play on Living Room" while connected (part 4 spec §1, plan ruling P4).
        return companion?.playTitle(title) ?? title
    }

    /// Plays as a card's Play does (`StarkfinPosterPlay`): a show plays its next episode.
    private func play(_ item: BaseItemDto) {
        guard !isStartingPlayback else { return }

        isStartingPlayback = true

        Task {
            defer { isStartingPlayback = false }

            guard let intent = await StarkfinPosterPlay.intent(for: item) else { return }

            playMedia(intent: intent)
        }
    }

    private func open(_ item: BaseItemDto) {
        router.route(to: .item(item: item))
    }

    private func accessibilityText(_ item: BaseItemDto, index: Int, count: Int) -> String {
        // VoiceOver reads the details as a list ("2021, R"), not the line's dots.
        let details = HeroMetadataFormatter.parts(for: HeroMetadata(item: item)).joined(separator: ", ")
        let parts = [StarkfinHeroArt.title(for: item), details, "\(index + 1) of \(count)"]
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        let pages = pages(for: candidates.items)
        let index = index(in: pages)
        let current = pages.indices.contains(index) ? pages[index].item : nil

        VStack(spacing: isWide ? 14 : 12) {
            // A paging scroll view rather than a page `TabView`: it takes the height of its tallest page, so the
            // text below the iPhone's picture never clips, whatever the title's length or the text size.
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(pages) { page in
                        let item = displayed(page.item)

                        StarkfinHeroPage(
                            item: item,
                            isWide: isWide,
                            playTitle: playTitle(for: item),
                            isStartingPlayback: isStartingPlayback,
                            play: { play(item) },
                            info: { open(item) }
                        )
                        .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: selection(in: pages))
            // A scroll view runs on under the iPad's sidebar, where the title before this one would show through.
            .clipped()

            if pages.count > 1 {
                StarkfinHeroDots(count: pages.count, index: index)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: current.map { accessibilityText($0, index: index, count: pages.count) } ?? ""))
        .accessibilityHint("Swipe up or down to change the title.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                select(index + 1, in: pages)
            case .decrement:
                select(index - 1, in: pages)
            @unknown default:
                break
            }
        }
        .accessibilityAction {
            if let current {
                open(current)
            }
        }
        .accessibilityAction(named: Text(current.map(playTitle(for:)) ?? L10n.play)) {
            if let current {
                play(current)
            }
        }
        .accessibilityAction(named: Text(L10n.info)) {
            if let current {
                open(current)
            }
        }
        .onChange(of: pages.map(\.id)) { _, ids in
            // A title that left the rows (watched to the end, removed) leaves the hero on the first.
            if let selectedID, !ids.contains(selectedID) {
                self.selectedID = ids.first
            }
        }
        // iPad: the shown title's full item for its overview, then the next one's, so a swipe rarely waits.
        .task(id: isWide ? current?.id : nil) {
            guard isWide, let current else { return }

            await details.load(current)

            if pages.indices.contains(index + 1) {
                await details.load(pages[index + 1].item)
            }
        }
    }
}

/// One title: the backdrop (a tap opens the title), its logo or name, one line of details, on iPad a 2-line overview,
/// and Play/Resume and Info.
private struct StarkfinHeroPage: View {

    private enum Layout {
        /// iPad: the picture's share of the width, and the text column's, as in the Apple TV's hero.
        static let wideBackdropFraction: CGFloat = 0.85
        static let wideTextFraction: CGFloat = 0.4
        /// iPad: how far in from the picture's left edge it fades in.
        static let wideLeadingFade: CGFloat = 0.55
        /// iPad: how far in from the picture's left edge the dark scrim reaches, so the text column always sits on a
        /// dark area (the Apple TV's left scrim; owner 18 Nov).
        static let wideLeadingScrim: CGFloat = 0.75
    }

    /// iPhone: the picture starts below the status bar and the Dynamic Island.
    @Environment(\.starkfinStatusBarInset)
    private var statusBarInset

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize

    let item: BaseItemDto
    let isWide: Bool
    let playTitle: String
    let isStartingPlayback: Bool
    let play: () -> Void
    let info: () -> Void

    var body: some View {
        if isWide {
            wide
        } else {
            compact
        }
    }

    private var backdropSources: [ImageSource] {
        StarkfinHeroArt.backdropSources(for: item)
    }

    /// iPhone: the picture at the full width and 16:9, below the status bar and the Dynamic Island (owner 18 Nov),
    /// then the text and buttons below it.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 0) {
            StarkfinHeroBackdrop(sources: backdropSources, bottomFade: 0.2)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .contentShape(Rectangle())
                .onTapGesture(perform: info)
                .padding(.top, statusBarInset)
                .starkfinHeroTopReflection(sources: backdropSources, inset: statusBarInset)

            VStack(alignment: .leading, spacing: 10) {
                StarkfinHeroLogo(item: item, maxWidth: 260, maxHeight: 72)

                detailsLine

                buttons
            }
            .padding(.horizontal, EdgeInsets.edgePadding)
            .padding(.top, 4)
        }
    }

    /// iPad: the picture on the right at 16:9, fading in from the left, with the text column over the fade. The
    /// hero is as tall as the picture, or as the text if that's taller (large text sizes).
    private var wide: some View {
        ZStack(alignment: .bottomLeading) {
            // The picture's height, at its share of the width.
            Color.clear
                .aspectRatio(16.0 / 9.0 / Layout.wideBackdropFraction, contentMode: .fit)

            VStack(alignment: .leading, spacing: 12) {
                StarkfinHeroLogo(item: item, maxWidth: 360, maxHeight: 120, titleFont: .largeTitle)

                detailsLine

                Text(item.overview ?? "")
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(2, reservesSpace: true)

                buttons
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
            .contentShape(Rectangle())
            .onTapGesture(perform: info)
        }
    }

    @ViewBuilder
    private var detailsLine: some View {
        let line = HeroMetadataFormatter.line(for: HeroMetadata(item: item))
        if line.isNotEmpty {
            Text(line)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(StarkfinTheme.dimText)
                .lineLimit(1)
        }
    }

    private var buttons: some View {
        // At the accessibility text sizes the buttons stack, so their labels aren't cut to "Pl…" and "In…".
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))

        return layout {
            Button(action: play) {
                Label(playTitle, systemImage: "play.fill")
            }
            .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
            .disabled(isStartingPlayback)

            Button(action: info) {
                Label(L10n.info, systemImage: "info.circle")
            }
            .buttonStyle(StarkfinPillButtonStyle())
        }
    }
}

/// The page dots under the hero. VoiceOver reads the position in the hero's label instead.
private struct StarkfinHeroDots: View {

    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0 ..< count, id: \.self) { dot in
                Circle()
                    .fill(dot == index ? StarkfinTheme.accent : StarkfinTheme.dimText.opacity(0.45))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}
