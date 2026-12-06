//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import StarkfinKit
import SwiftUI

/// Spec 5.7 Requests page: the user's requests, newest first, as poster cards with a status badge.
/// An available title opens its Jellyfin page; anything else opens the request detail page.
struct StarkfinRequestsView: View {

    @Injected(\.currentUserSession)
    private var userSession

    @PlayMedia
    private var playMedia
    @Router
    private var router

    @TabItemSelected
    private var tabItemSelected

    @StateObject
    private var viewModel: StarkfinRequestsViewModel

    /// The card whose library lookup is running: it shows a spinner, and other presses wait (NER-868 L1).
    @State
    private var openingKey: String?
    @State
    private var openTask: Task<Void, Never>?
    /// A request sent from a card's menu failed (NER-901).
    @State
    private var requestError: Error?

    init(seerr: SeerrConnection, showsDiscover: Bool) {
        self._viewModel = StateObject(wrappedValue: StarkfinRequestsViewModel(seerr: seerr, showsDiscover: showsDiscover))
    }

    private let columns = [
        GridItem(.adaptive(minimum: StarkfinSeerrPosterCard.width), spacing: EdgeInsets.itemSpacing, alignment: .top),
    ]

    var body: some View {
        ZStack {
            if viewModel.showsDiscover {
                rowsPage
            } else {
                requestsGrid
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
        .errorMessage($requestError)
        // One list scan per visit (A10X: a few pages at most). Coming back from a page pushed from here
        // doesn't count: tvOS doesn't call `onAppear` again then (NER-883).
        // The Discover rows fetch at most every `SeerrDiscoverRules.timeToLive`.
        .onAppear {
            viewModel.refresh()
            viewModel.refreshDiscover()
        }
        .onDisappear {
            openTask?.cancel()
            openTask = nil
            openingKey = nil
            viewModel.cancelLoading()
        }
        // A request sent from a page pushed from here: re-read My requests while that page is still up,
        // so it's current on the way back. Discover cards take their status from it (NER-883).
        .onReceive(NotificationCenter.default.publisher(for: .starkfinSeerrRequestSent)) { _ in
            viewModel.refresh()
        }
        // Selecting Requests again in the sidebar refreshes too, Discover included.
        .onReceive(tabItemSelected) { event in
            if event.isRepeat, event.isRoot {
                viewModel.refresh()
                viewModel.refreshDiscover(force: true)
            }
        }
    }

    // MARK: - Restricted profiles: the user's requests as a grid

    @ViewBuilder
    private var requestsGrid: some View {
        switch viewModel.state {
        // Loading and empty take focus, as upstream's tab roots do (`ContentGroupView`): with nothing
        // focusable, Right can't leave the open sidebar (NER-863).
        case .loading:
            ProgressView()
                .focusable()
                .focusEffectDisabled()

        case let .content(requests, emptyMessage):
            if requests.isEmpty {
                Text(emptyMessage)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StarkfinTheme.dimText)
                    .focusable()
                    .focusEffectDisabled()
            } else {
                grid(requests)
            }

        case .error:
            StarkfinInlineError(message: SeerrErrorMessage.load) {
                viewModel.refresh()
            }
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
                LazyVStack(alignment: .leading, spacing: 0) {
                    if myRequests.isNotEmpty {
                        row("My requests") {
                            ForEach(myRequests) { request in
                                card(request)
                            }
                        }
                    }

                    ForEach(viewModel.discoverRows, id: \.row) { entry in
                        row(entry.row.title) {
                            ForEach(entry.titles, id: \.rowID) { result in
                                discoverCard(result)
                            }
                        }
                    }
                }
                .padding(.vertical, 40)
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        } else if isMyRequestsLoading || !viewModel.isDiscoverEmpty {
            // Focusable for the same reason as the grid's loading state (NER-863).
            ProgressView()
                .focusable()
                .focusEffectDisabled()
        } else if case let .content(_, emptyMessage) = viewModel.state {
            // No requests, and Discover had nothing to show.
            Text(emptyMessage)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(StarkfinTheme.dimText)
                .focusable()
                .focusEffectDisabled()
        } else {
            StarkfinInlineError(message: SeerrErrorMessage.load) {
                viewModel.refresh()
                viewModel.refreshDiscover(force: true)
            }
        }
    }

    /// A titled row of poster cards, styled like the search page's "Not in your library" row.
    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.text)
                .edgePadding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: EdgeInsets.itemSpacing) {
                    content()
                }
                .edgePadding(.horizontal)
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 60)
        .focusSection()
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
            badge: badge,
            isOpening: openingKey == key,
            playAction: target.flatMap(playAction(for:)),
            menu: target.map(menu(for:))
        ) {
            guard let target else { return }

            open(target)
        }
    }

    private func grid(_ requests: [SeerrMediaRequest]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 60) {
                ForEach(requests) { request in
                    card(request)
                }
            }
            .edgePadding()
        }
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
    }

    private func card(_ request: SeerrMediaRequest) -> some View {
        let badge = SeerrStatusMapping.badge(requestStatus: request.status, mediaStatus: request.media?.status)

        let target = target(for: request, badge: badge)

        return StarkfinRequestCard(
            request: request,
            badge: badge,
            viewModel: viewModel,
            isOpening: openingKey == Self.cardKey(for: request),
            playAction: target.flatMap(playAction(for:)),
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

    private func open(_ target: CardTarget) {
        open(
            key: target.key,
            mediaType: target.mediaType,
            tmdbID: target.tmdbID,
            title: target.title,
            jellyfinMediaID: target.jellyfinMediaID,
            isInLibrary: target.isInLibrary
        )
    }

    // MARK: - Card actions (NER-901)

    /// Play/Pause plays a title that's in the library; elsewhere the press does nothing, so a stray press
    /// can't send a request.
    private func playAction(for target: CardTarget) -> (() -> Void)? {
        guard target.isInLibrary else { return nil }

        return { play(target, fromBeginning: false) }
    }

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

    /// Plays the library copy as a library poster would (`StarkfinPosterPlay`): a movie resumes, a series
    /// plays its next-up episode. A title the lookup can't find opens its request page instead.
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

    /// Requests a movie straight from the menu, with the same checks and body as its request page. If the
    /// fresh details say it can't be requested after all, the request page opens to show why. My requests
    /// re-reads afterwards, so the card's badge updates.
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

    /// A title in the library opens its library page, so it can be played; anything else, or one the
    /// library lookup can't find yet, opens the request detail page. The lookup can take a few round
    /// trips: the pressed card shows a spinner meanwhile, so a second press isn't a silent no-op.
    private func open(key: String, mediaType: SeerrMediaType, tmdbID: Int, title: String?, jellyfinMediaID: String?, isInLibrary: Bool) {
        guard openingKey == nil else { return }

        let requestDetail = NavigationRoute.starkfinRequestDetail(seerr: viewModel.seerr, mediaType: mediaType, tmdbID: tmdbID)

        guard isInLibrary else {
            router.route(to: requestDetail)
            return
        }

        openingKey = key

        openTask = Task {
            defer {
                if openingKey == key {
                    openingKey = nil
                }
            }

            let item = await StarkfinLibraryLookup.item(
                tmdbID: tmdbID,
                mediaType: mediaType,
                title: title,
                jellyfinMediaID: jellyfinMediaID,
                seerr: viewModel.seerr,
                userSession: userSession
            )

            // Left the page meanwhile: route nowhere, not even to the request detail.
            guard !Task.isCancelled else { return }

            // Not found in the library (yet): the request page still shows its status.
            router.route(to: item.map { NavigationRoute.item(item: $0) } ?? requestDetail)
        }
    }
}

/// What a Requests page card points at (NER-901).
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

    /// Worth offering Request: nothing requested or in the library yet, or removed since; for a show, also
    /// one that's partly in the library. The request page re-checks with fresh details.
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

/// One of the user's requests, titled as its details arrive. The details land in this card's state,
/// so each reply redraws only this card, not the whole grid (NER-868 L7).
private struct StarkfinRequestCard: View {

    let request: SeerrMediaRequest
    let badge: SeerrBadge
    /// Not observed: the card must not redraw for the page's other changes.
    let viewModel: StarkfinRequestsViewModel
    let isOpening: Bool
    let playAction: (() -> Void)?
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
            badge: badge,
            isOpening: isOpening,
            playAction: playAction,
            menu: menu,
            action: action
        )
        // Always ask: a sibling card for the same title may have filled the cache after this body ran, and
        // the cache isn't observed, so only `loaded` redraws the card. A cached value returns at once.
        .task {
                loaded = await viewModel.loadSummary(for: request) ?? loaded
            }
    }
}

extension TabItem {

    static let starkfinRequestsID = "starkfin-requests"

    /// The Requests sidebar item. Only added when requests are available (spec 5.1).
    static func starkfinRequests(seerr: SeerrConnection, showsDiscover: Bool) -> TabItem {
        TabItem(
            id: starkfinRequestsID,
            title: "Requests",
            systemImage: "tray.full"
        ) {
            StarkfinRequestsView(seerr: seerr, showsDiscover: showsDiscover)
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}
