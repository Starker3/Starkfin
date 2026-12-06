//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Requests/StarkfinRequestsView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import StarkfinKit
import SwiftUI

/// The Requests tab on iOS (part 3 spec §1). A Full profile gets My requests as a row, then the Discover rows
/// (Trending, Popular movies, Popular series, Coming soon); a Restricted profile gets only its requests, as a poster
/// grid, because Seerr's lists aren't age-filtered (owner, 2 Nov). Owns the page's view model.
struct StarkfinRequestsView: View {

    @StateObject
    private var viewModel: StarkfinRequestsViewModel

    init(seerr: SeerrConnection, showsDiscover: Bool) {
        self._viewModel = StateObject(wrappedValue: StarkfinRequestsViewModel(seerr: seerr, showsDiscover: showsDiscover))
    }

    var body: some View {
        StarkfinRequestsPage(viewModel: viewModel, layout: viewModel.showsDiscover ? .rows : .grid)
            .navigationTitle("Requests")
    }
}

@MainActor
extension NavigationRoute {

    /// My requests' whole list, as a grid: its row title opens it (spec §1). It shares the tab's view model, so the
    /// cards keep the titles already fetched.
    static func starkfinMyRequests(viewModel: StarkfinRequestsViewModel) -> NavigationRoute {
        NavigationRoute(id: "starkfin-my-requests") {
            StarkfinRequestsPage(viewModel: viewModel, layout: .grid)
                .navigationTitle("My requests")
                .toolbarTitleDisplayMode(.inline)
        }
    }
}

/// The user's requests as rows or a grid, with the Apple TV's card actions. Select: a title in the library opens its
/// Starkfin page (found by `StarkfinLibraryLookup`, with a spinner on the card); anything else opens the request
/// page. Long press: the NER-901 menu.
struct StarkfinRequestsPage: View {

    enum Layout {
        /// My requests, then the Discover rows (Full profiles).
        case rows
        /// The user's requests only (Restricted profiles, and My requests' full list).
        case grid
    }

    private static let topID = "starkfin-requests-top"

    @Injected(\.currentUserSession)
    private var userSession

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass

    @PlayMedia
    private var playMedia
    @Router
    private var router

    @TabItemSelected
    private var tabItemSelected

    @ObservedObject
    var viewModel: StarkfinRequestsViewModel

    let layout: Layout

    /// The card whose library lookup is running: it shows a spinner, and other taps wait (NER-868 L1).
    @State
    private var openingKey: String?
    @State
    private var openTask: Task<Void, Never>?
    /// A request sent from a card's menu failed (NER-901).
    @State
    private var requestError: Error?

    /// Part 2's grid: posters at least 100 points wide, three across an upright iPhone.
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12, alignment: .top)]

    /// Part 2's row card width: about three posters across an upright iPhone.
    private var cardWidth: CGFloat {
        StarkfinCardSize.width(for: .portrait, sizeClass: horizontalSizeClass)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                switch layout {
                case .rows:
                    rowsPage
                case .grid:
                    requestsGrid
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .starkfinBackground()
            .errorMessage($requestError)
            // My requests is read each time the page appears; the Discover rows at most every
            // `SeerrDiscoverRules.timeToLive` (plan ruling P9).
            .onAppear {
                viewModel.refresh()
                if layout == .rows {
                    viewModel.refreshDiscover()
                }
            }
            // Only the card's own task: the loads finish on their own (each capped at `SeerrClient.listTimeout`), so
            // the full list, which shares the view model, isn't left loading (plan ruling P9).
            .onDisappear {
                openTask?.cancel()
                openTask = nil
                openingKey = nil
            }
            // A request sent anywhere in the app: re-read My requests. Discover cards take their status from it.
            .onReceive(NotificationCenter.default.publisher(for: .starkfinSeerrRequestSent)) { _ in
                viewModel.refresh()
            }
            // Tapping Requests again at its root scrolls to the top and refreshes, Discover included (spec §1).
            .onReceive(tabItemSelected) { event in
                if event.isRepeat, event.isRoot {
                    withAnimation {
                        proxy.scrollTo(Self.topID, anchor: .top)
                    }
                    refreshAll()
                }
            }
        }
    }

    private func refreshAll() {
        viewModel.refresh()
        if layout == .rows {
            viewModel.refreshDiscover(force: true)
        }
    }

    private func emptyText(_ message: String) -> some View {
        // In a scroll view, so it pulls to refresh too (plan ruling P13).
        ScrollView {
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(StarkfinTheme.dimText)
                .padding(24)
                .containerRelativeFrame([.horizontal, .vertical])
        }
        .refreshable {
            refreshAll()
        }
    }

    // MARK: - Restricted profiles, and the full list: a grid

    @ViewBuilder
    private var requestsGrid: some View {
        switch viewModel.state {
        case .loading:
            ProgressView()

        case let .content(requests, emptyMessage):
            if requests.isEmpty {
                emptyText(emptyMessage)
            } else {
                grid(requests)
            }

        case .error:
            StarkfinInlineError(message: SeerrErrorMessage.load) {
                viewModel.refresh()
            }
        }
    }

    private func grid(_ requests: [SeerrMediaRequest]) -> some View {
        ScrollView {
            Color.clear
                .frame(height: 0)
                .id(Self.topID)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(requests) { request in
                    card(request)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            viewModel.refresh()
        }
    }

    // MARK: - Full profiles: My requests, then the Discover rows (M6)

    private var myRequests: [SeerrMediaRequest] {
        if case let .content(requests, _) = viewModel.state {
            return requests
        }
        return []
    }

    private var isMyRequestsLoading: Bool {
        if case .loading = viewModel.state {
            return true
        }
        return false
    }

    @ViewBuilder
    private var rowsPage: some View {
        let hasRows = myRequests.isNotEmpty || viewModel.discoverRows.isNotEmpty

        if hasRows {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: StarkfinGroupStack.spacing) {
                    Color.clear
                        .frame(height: 0)
                        .id(Self.topID)

                    if myRequests.isNotEmpty {
                        row("My requests", opensList: true) {
                            ForEach(myRequests) { request in
                                card(request)
                                    .frame(width: cardWidth)
                            }
                        }
                    }

                    ForEach(viewModel.discoverRows, id: \.row) { entry in
                        row(entry.row.title, opensList: false) {
                            ForEach(entry.titles, id: \.rowID) { result in
                                discoverCard(result)
                                    .frame(width: cardWidth)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                refreshAll()
            }
        } else if isMyRequestsLoading || !viewModel.isDiscoverEmpty {
            ProgressView()
        } else if case let .content(_, emptyMessage) = viewModel.state {
            // No requests, and Discover had nothing to show.
            emptyText(emptyMessage)
        } else {
            StarkfinInlineError(message: SeerrErrorMessage.load) {
                refreshAll()
            }
        }
    }

    /// A titled row of Seerr cards, in part 2's row style. Only My requests' title opens a list: the Apple TV fetches
    /// just the first page of each Discover list.
    private func row(_ title: String, opensList: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            StarkfinRowTitle(
                title: title,
                action: opensList ? { router.route(to: .starkfinMyRequests(viewModel: viewModel)) } : nil
            )
            .padding(.horizontal, EdgeInsets.edgePadding)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    content()
                }
                .padding(.horizontal, EdgeInsets.edgePadding)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func discoverCard(_ result: SeerrSearchResult) -> some View {
        // My requests is fresher than the Discover rows: a title requested since shows it.
        let badge = SeerrDiscoverRules.badge(for: result, myRequests: myRequests)
        let key = "discover-\(result.rowID)"

        let target = result.type.map {
            CardTarget(
                key: key,
                mediaType: $0,
                tmdbID: result.id,
                title: result.displayTitle,
                jellyfinMediaID: result.mediaInfo?.jellyfinMediaId,
                badge: badge
            )
        }

        return StarkfinSeerrPosterCard(
            title: result.displayTitle,
            posterPath: result.posterPath,
            mediaType: result.type,
            badge: badge,
            isOpening: openingKey == key,
            menu: target.map(menu(for:))
        ) {
            guard let target else { return }

            open(target)
        }
    }

    private func card(_ request: SeerrMediaRequest) -> some View {
        let badge = SeerrStatusMapping.badge(requestStatus: request.status, mediaStatus: request.media?.status)
        let target = target(for: request, badge: badge)

        return StarkfinRequestCard(
            request: request,
            badge: badge,
            viewModel: viewModel,
            isOpening: openingKey == Self.cardKey(for: request),
            menu: target.map(menu(for:))
        ) {
            guard let target else { return }

            open(target)
        }
    }

    private func target(for request: SeerrMediaRequest, badge: SeerrBadge) -> CardTarget? {
        guard let mediaType = request.mediaType, let tmdbID = request.media?.tmdbId else { return nil }

        return CardTarget(
            key: Self.cardKey(for: request),
            mediaType: mediaType,
            tmdbID: tmdbID,
            title: viewModel.summary(for: request)?.displayTitle,
            jellyfinMediaID: request.media?.jellyfinMediaId,
            badge: badge
        )
    }

    // MARK: - Card actions (NER-901)

    private func menu(for target: CardTarget) -> () -> AnyView {
        {
            AnyView(menuItems(for: target))
        }
    }

    @ViewBuilder
    private func menuItems(for target: CardTarget) -> some View {
        if target.isInLibrary {
            Button(L10n.play, systemImage: "play.fill") {
                play(target, fromBeginning: false)
            }

            Button(L10n.playFromBeginning, systemImage: "gobackward") {
                play(target, fromBeginning: true)
            }

            Button("Open in library", systemImage: "rectangle.stack") {
                open(target)
            }
        }

        if target.canOfferRequest {
            switch target.mediaType {
            case .movie:
                Button("Request", systemImage: "paperplane") {
                    requestMovie(target)
                }

            case .tv:
                // Shows need the season picker, which is on the request page.
                Button(target.badge == .partiallyAvailable ? "Request more seasons…" : "Request…", systemImage: "paperplane") {
                    router.route(to: requestDetail(for: target))
                }
            }
        }

        Button("Request details", systemImage: "info.circle") {
            router.route(to: requestDetail(for: target))
        }
    }

    private func requestDetail(for target: CardTarget) -> NavigationRoute {
        .starkfinRequestDetail(seerr: viewModel.seerr, mediaType: target.mediaType, tmdbID: target.tmdbID)
    }

    /// Plays the library copy as a library poster would (`StarkfinPosterPlay`): a movie resumes, a series plays its
    /// next-up episode. A title the lookup can't find opens its request page instead.
    private func play(_ target: CardTarget, fromBeginning: Bool) {
        guard openingKey == nil else { return }

        openingKey = target.key

        openTask = Task {
            defer {
                if openingKey == target.key {
                    openingKey = nil
                }
            }

            let item = await StarkfinLibraryLookup.item(
                tmdbID: target.tmdbID,
                mediaType: target.mediaType,
                title: target.title,
                jellyfinMediaID: target.jellyfinMediaID,
                seerr: viewModel.seerr,
                userSession: userSession
            )

            guard !Task.isCancelled else { return }
            guard let item else {
                router.route(to: requestDetail(for: target))
                return
            }
            guard let intent = await StarkfinPosterPlay.intent(for: item, fromBeginning: fromBeginning) else {
                router.route(to: .item(item: item))
                return
            }
            guard !Task.isCancelled else { return }

            playMedia(intent: intent)
        }
    }

    /// Requests a movie straight from the menu, with the same checks and body as its request page. If the fresh
    /// details say it can't be requested after all, the request page opens to show why. My requests re-reads
    /// afterwards, so the card's badge updates.
    private func requestMovie(_ target: CardTarget) {
        guard openingKey == nil else { return }

        openingKey = target.key

        openTask = Task {
            defer {
                if openingKey == target.key {
                    openingKey = nil
                }
            }

            do {
                let details = try await viewModel.seerr.client.details(.movie, tmdbID: target.tmdbID)

                guard !Task.isCancelled else { return }
                guard SeerrRequestRules.options(mediaType: .movie, details: details).canRequest else {
                    router.route(to: requestDetail(for: target))
                    return
                }

                _ = try await viewModel.seerr.client.request(SeerrRequestRules.body(mediaType: .movie, details: details))

                NotificationCenter.default.post(name: .starkfinSeerrRequestSent, object: nil)
            } catch is CancellationError {
                return
            } catch {
                requestError = SeerrActionError(error)
            }
        }
    }

    private static func cardKey(for request: SeerrMediaRequest) -> String {
        "request-\(request.id)"
    }

    /// A title in the library opens its Starkfin page, so it can be played; anything else, or one the lookup can't
    /// find yet, opens the request page. The lookup can take a few round trips: the tapped card shows a spinner, and
    /// other taps wait.
    private func open(_ target: CardTarget) {
        guard openingKey == nil else { return }

        let requestDetail = requestDetail(for: target)

        guard target.isInLibrary else {
            router.route(to: requestDetail)
            return
        }

        openingKey = target.key

        openTask = Task {
            defer {
                if openingKey == target.key {
                    openingKey = nil
                }
            }

            let item = await StarkfinLibraryLookup.item(
                tmdbID: target.tmdbID,
                mediaType: target.mediaType,
                title: target.title,
                jellyfinMediaID: target.jellyfinMediaID,
                seerr: viewModel.seerr,
                userSession: userSession
            )

            // Left the page meanwhile: route nowhere, not even to the request page.
            guard !Task.isCancelled else { return }

            // Not found in the library (yet): the request page still shows its status.
            router.route(to: item.map { NavigationRoute.item(item: $0) } ?? requestDetail)
        }
    }
}

/// What a Requests card points at (NER-901).
private struct CardTarget {

    let key: String
    let mediaType: SeerrMediaType
    let tmdbID: Int
    let title: String?
    let jellyfinMediaID: String?
    let badge: SeerrBadge?

    var isInLibrary: Bool {
        badge?.isInLibrary == true
    }

    /// Worth offering Request: nothing requested or in the library yet, or removed since; for a show, also one that's
    /// partly in the library. The request page re-checks with fresh details.
    var canOfferRequest: Bool {
        switch badge {
        case nil, .removed:
            true
        case .partiallyAvailable:
            mediaType == .tv
        default:
            false
        }
    }
}

/// One of the user's requests, titled as its details arrive. The details land in this card's state, so each reply
/// redraws only this card (NER-868 L7).
private struct StarkfinRequestCard: View {

    let request: SeerrMediaRequest
    let badge: SeerrBadge
    /// Not observed: the card must not redraw for the page's other changes.
    let viewModel: StarkfinRequestsViewModel
    let isOpening: Bool
    let menu: (() -> AnyView)?
    let action: () -> Void

    @State
    private var loaded: SeerrMediaDetails?

    private var summary: SeerrMediaDetails? {
        loaded ?? viewModel.summary(for: request)
    }

    var body: some View {
        StarkfinSeerrPosterCard(
            title: summary?.displayTitle ?? " ",
            posterPath: summary?.posterPath,
            mediaType: request.mediaType,
            badge: badge,
            isOpening: isOpening,
            menu: menu,
            action: action
        )
        // Always ask: a sibling card for the same title may have filled the cache after this body ran. A cached value
        // returns at once.
        .task {
                loaded = await viewModel.loadSummary(for: request) ?? loaded
            }
    }
}

extension TabItem {

    static let starkfinRequestsID = "starkfin-requests"

    /// The Requests tab, added only when requests are available (spec §1). Icon `tray.full`, as on the Apple TV.
    @MainActor
    static func starkfinRequests(seerr: SeerrConnection, showsDiscover: Bool) -> TabItem {
        TabItem(id: starkfinRequestsID, title: "Requests", systemImage: "tray.full") {
            StarkfinRequestsView(seerr: seerr, showsDiscover: showsDiscover)
        }
    }
}
