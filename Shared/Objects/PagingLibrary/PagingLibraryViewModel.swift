//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import FactoryKit
import Foundation
import IdentifiedCollections
import JellyfinAPI

let defaultPagingLibraryPageSize = 50

@MainActor
@Stateful(conformances: [WithRefresh.self])
class PagingLibraryViewModel<Library: PagingLibrary>: ViewModel, Identifiable {

    typealias Background = _BackgroundActions
    typealias Element = Library.Element
    typealias PageElement = Library.PageElement
    typealias Environment = Library.Environment

    @CasePathable
    enum Action {

        case refresh
        case getNextPage
        case getRandomItem
        case getNextSearchPage
        case search(query: String)

        case _actuallyGetNextPage

        var transition: Transition {
            switch self {
            case .refresh:
                .to(.refreshing, then: .content)
                    .whenBackground(.refreshing)

            case .getNextPage:
                .none

            case .getRandomItem:
                .background(.gettingRandomItem)

            case .getNextSearchPage:
                .background(.gettingNextSearchPage)

            case .search:
                .background(.searching)
                    .onRepeat(.cancel)

            case ._actuallyGetNextPage:
                .background(.gettingNextPage)
            }
        }
    }

    enum BackgroundState {

        case refreshing
        case gettingNextPage
        case gettingRandomItem
        case gettingNextSearchPage
        case searching
    }

    enum Event {

        case gotRandomItem(Element)
    }

    enum State {

        case content
        case error
        case initial
        case refreshing
    }

    // Collections retain records that the session store holds weakly
    @Published
    private(set) var elements: IdentifiedArrayOf<Element>

    @Published
    var environment: Environment {
        didSet {
            guard environment != oldValue else { return }

            generation += 1
            searchGeneration += 1
            elements.removeAll()
            searchElements.removeAll()
            nextOffset = 0
            nextSearchOffset = 0
            hasNextPage = library.hasNextPage
            hasNextSearchPage = false
        }
    }

    @Published
    private(set) var searchElements: IdentifiedArrayOf<Element>

    @Published
    var searchQuery: String = "" {
        didSet {
            guard searchQuery.nilIfBlank != oldValue.nilIfBlank
            else { return }

            searchGeneration += 1
            hasNextSearchPage = false
            searchElements.removeAll()
            nextSearchOffset = 0
        }
    }

    let library: Library
    let pageSize: Int

    private var nextOffset = 0
    private var nextSearchOffset = 0

    // Generations prevent responses for replaced collections from updating the store
    private var generation = 0
    private var searchGeneration = 0
    private var isInvalidated = false

    private var hasNextPage: Bool
    private var hasNextSearchPage: Bool
    private var storeRefreshTask: AnyCancellable?
    #if os(tvOS)
    /// Starkfin: a store refresh held while something plays (`StarkfinPlaybackHold`).
    private var playbackHold: AnyCancellable?
    /// Starkfin: true while a page this collection fetched is being stored (`materialize`).
    private var isStoringOwnPage = false
    #endif
    #if os(iOS)
    /// Starkfin for iOS: as on tvOS, true while a page this collection fetched is being stored (`materialize`).
    private var isStoringOwnPage = false
    #endif
    private var hasPendingStoreRefresh = false
    private var lastStoreRefresh = Date.distantPast
    /// Starkfin (Apple TV and iOS): what last asked for a store-change refresh, for its debug line (NER-795).
    private var storeRefreshTrigger: RowRefreshTrigger = .userDataChanged

    nonisolated let id: String

    var isSearchActive: Bool {
        normalizedSearchQuery.isNotEmpty
    }

    var isSearchSupported: Bool {
        searchableLibrary != nil
    }

    var displayedElements: IdentifiedArrayOf<Element> {
        isSearchActive ? searchElements : elements
    }

    private var normalizedSearchQuery: String {
        searchQuery.nilIfBlank ?? ""
    }

    private var searchableLibrary: any SearchablePagingLibrary<Element, Environment, PageElement>? {
        library as? any SearchablePagingLibrary<Element, Environment, PageElement>
    }

    init(
        library: Library,
        pageSize: Int = defaultPagingLibraryPageSize,
        userSession: UserSession? = Container.shared.currentUserSession()
    ) {
        self.id = library.parent.pagingLibraryID
        self.elements = IdentifiedArray([], uniquingIDsWith: { existing, _ in existing })
        self.environment = library.environment ?? .default
        self.searchElements = IdentifiedArray([], uniquingIDsWith: { existing, _ in existing })
        self.hasNextPage = library.hasNextPage
        self.hasNextSearchPage = false
        self.library = library
        self.pageSize = pageSize

        super.init()
        self.userSession = userSession

        userSession?.items
            .changes
            .sink { [weak self] change in
                guard let self else { return }

                switch change {
                case let .updated(update):
                    #if os(tvOS)
                    // Starkfin: a page this collection just fetched is the freshest data it can get.
                    // Refreshing for the changes storing it reports fetched the same page again, and
                    // on Home that repeated for every row (open bug 2).
                    guard !self.isStoringOwnPage else { return }

                    #endif
                    #if os(iOS)
                    // Starkfin for iOS: as on tvOS, the page this collection just fetched isn't fetched again for
                    // the changes storing it reports (Home rows refetched themselves, the Apple TV's open bug 2).
                    guard !self.isStoringOwnPage else { return }

                    #endif
                    // Confirmed progress can move items into or out of filtered collections
                    if update.userDataChanged,
                       self.library.shouldRefreshForUserDataChange(environment: self.environment)
                    {
                        self.reconcileMembership(withID: update.itemID)
                        self.scheduleRefreshForStoreChange(trigger: .userDataChanged)
                    }

                case .libraryChanged:
                    // TODO: determine if always safe
                    self.scheduleRefreshForStoreChange(trigger: .libraryChanged)

                case let .deleted(id):
                    let removed = self.removeElements { self.matchesItemID($0.id, id) }

                    // Deleting an unloaded row can still shift server page offsets
                    if removed || self.library.hasNextPage {
                        self.scheduleRefreshForStoreChange(trigger: .itemDeleted)
                    }

                case .invalidated:
                    self.invalidateItems()
                }
            }
            .store(in: &cancellables)

        $searchQuery
            .dropFirst()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .removeDuplicates()
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] query in
                guard let self, !self.isInvalidated else { return }

                self.search(query: query)
            }
            .store(in: &cancellables)
    }

    func refreshForEnvironmentChange() {
        refresh()

        if isSearchActive {
            search(query: normalizedSearchQuery)
        }
    }

    private func reconcileMembership(withID id: String) {
        _ = removeElements { element in
            matchesItemID(element.id, id) && !library.includes(element, environment: environment)
        }
    }

    private func removeElements(where shouldRemove: (Element) -> Bool) -> Bool {
        var removed = false

        if elements.contains(where: shouldRemove) {
            elements.removeAll(where: shouldRemove)
            removed = true
        }

        if searchElements.contains(where: shouldRemove) {
            searchElements.removeAll(where: shouldRemove)
            removed = true
        }

        return removed
    }

    private func matchesItemID(_ elementID: Element.ID, _ itemID: String) -> Bool {
        (elementID as? ItemEntry.ID)?.itemID == itemID ||
            (elementID as? String) == itemID || (elementID as? String?) == itemID
    }

    private func invalidateItems() {
        generation += 1
        searchGeneration += 1
        isInvalidated = true
        storeRefreshTask?.cancel()
        storeRefreshTask = nil
        hasPendingStoreRefresh = false
        elements.removeAll()
        searchElements.removeAll()
        nextOffset = 0
        nextSearchOffset = 0
        hasNextPage = false
        hasNextSearchPage = false
        cancel()
    }

    private func materialize(_ response: [PageElement], pageState: LibraryPageState) throws -> [Element] {
        #if os(tvOS)
        // Starkfin: storing the page reports its changes synchronously; this collection ignores them.
        isStoringOwnPage = true
        defer { isStoringOwnPage = false }

        #endif
        #if os(iOS)
        // Starkfin for iOS: as on tvOS, storing the page reports its changes synchronously; this collection ignores them.
        isStoringOwnPage = true
        defer { isStoringOwnPage = false }

        #endif
        return try library.materialize(response, pageState: pageState).filter { library.includes($0, environment: environment) }
    }

    private func scheduleRefreshForStoreChange(trigger: RowRefreshTrigger? = nil) {
        guard !isInvalidated else { return }

        hasPendingStoreRefresh = true
        if let trigger {
            storeRefreshTrigger = trigger
        }

        #if os(tvOS)
        // Starkfin: progress reports during playback reloaded Continue Watching and Next Up every five
        // seconds behind the player. Hold until playback ends, then refresh once.
        let isHeld = StarkfinPlaybackHold.hold(&playbackHold) { [weak self] in
            self?.playbackHold = nil
            self?.scheduleRefreshForStoreChange()
        }
        guard !isHeld else { return }

        #endif

        guard storeRefreshTask == nil else { return }

        // Coalesce store changes and space automatic refreshes at least five seconds apart
        // Starkfin (Apple TV and iOS): counted from the row's own last load too, so a burst of changes at sign-in is one
        // refresh 5 s after the load, not one at +0.35 s and another 5 s later (NER-795).
        let delay = HomeRowRefreshRules.storeRefreshDelay(
            secondsSinceLastLoad: lastStoreRefresh == .distantPast ? nil : Date.now.timeIntervalSince(lastStoreRefresh)
        )

        storeRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))

            guard !Task.isCancelled, let self, !self.isInvalidated else { return }

            self.hasPendingStoreRefresh = false

            // Starkfin (Apple TV and iOS): one debug line per refresh, naming its trigger and the row, never an id
            // (NER-795).
            self.logger.debug("\(HomeRowRefreshRules.debugLine(trigger: self.storeRefreshTrigger, row: self.library.parent.displayTitle))")

            await self.background.refresh()

            guard !Task.isCancelled else { return }

            if self.isSearchActive {
                await self.search(query: self.normalizedSearchQuery)
            }

            guard !Task.isCancelled else { return }

            self.lastStoreRefresh = Date.now
            self.storeRefreshTask = nil

            // Changes received during this refresh need another pass
            if self.hasPendingStoreRefresh {
                self.scheduleRefreshForStoreChange()
            }
        }
        .asAnyCancellable()
    }

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        guard !isInvalidated else { return }

        generation += 1
        hasNextPage = true
        nextOffset = 0

        if !StateTask.isBackground {
            elements.removeAll()
        }

        try await loadPage(replacing: true)
    }

    @Function(\Action.Cases.getNextPage)
    private func _getNextPage() async throws {
        guard hasNextPage, !isInvalidated, !background.is(.refreshing) else { return }

        await _actuallyGetNextPage()
    }

    @Function(\Action.Cases._actuallyGetNextPage)
    private func __actuallyGetNextPage() async throws {
        guard hasNextPage, !isInvalidated, !background.is(.refreshing) else { return }

        try await loadPage(replacing: false)
    }

    private func loadPage(replacing: Bool) async throws {
        let requestGeneration = generation
        var replacing = replacing

        while !Task.isCancelled, !isInvalidated {
            let offset = replacing ? 0 : nextOffset
            let page = try pageState(offset: offset, pageSize: pageSize)
            let response = try await library.retrievePage(environment: environment, pageState: page)

            // Reject stale pages before their patches can change shared records
            guard !Task.isCancelled, requestGeneration == generation, !isInvalidated,
                  replacing || offset == nextOffset else { return }

            try page.userSession.items.validate()
            let previousCount = replacing ? 0 : elements.count

            let items = try IdentifiedArray(
                materialize(response, pageState: page),
                uniquingIDsWith: { existing, _ in existing }
            )

            let progress = page.progress(returnedCount: response.count)
            nextOffset = progress.nextOffset
            hasNextPage = library.hasNextPage && progress.hasNextPage

            if replacing {
                elements = items
                replacing = false
                // Starkfin (Apple TV and iOS): a row's own load counts as its latest refresh, so store changes
                // reported right after it wait the usual 5 s (NER-795).
                lastStoreRefresh = Date.now
            } else {
                elements.append(contentsOf: items.filter { elements[id: $0.id] == nil })
            }

            // Continue paging when filtered or duplicate rows add no visible items
            guard elements.count == previousCount, hasNextPage else { return }
        }
    }

    @Function(\Action.Cases.search)
    private func _search(_ query: String) async throws {
        guard !isInvalidated else { return }

        nextSearchOffset = 0
        searchElements.removeAll()

        guard query.isNotEmpty,
              searchableLibrary != nil
        else {
            hasNextSearchPage = false
            return
        }

        searchGeneration += 1
        hasNextSearchPage = true
        try await retrieveNextSearchPage(query: query)
    }

    @Function(\Action.Cases.getNextSearchPage)
    private func _getNextSearchPage() async throws {
        guard isSearchActive,
              hasNextSearchPage,
              !background.is(.searching)
        else { return }

        try await retrieveNextSearchPage(query: normalizedSearchQuery)
    }

    private func retrieveNextSearchPage(query: String) async throws {
        guard let searchableLibrary,
              hasNextSearchPage
        else { return }

        let requestGeneration = searchGeneration

        while !Task.isCancelled, !isInvalidated {
            let offset = nextSearchOffset
            let page = try pageState(offset: offset, pageSize: pageSize)

            let response = try await searchableLibrary.retrieveSearchPage(
                query: query,
                environment: environment,
                pageState: page
            )

            // A changed query must not publish its previous search results to the store
            guard !Task.isCancelled,
                  query == normalizedSearchQuery,
                  requestGeneration == searchGeneration,
                  offset == nextSearchOffset, !isInvalidated
            else { return }

            try page.userSession.items.validate()
            let previousCount = searchElements.count

            let items = try IdentifiedArray(
                materialize(response, pageState: page),
                uniquingIDsWith: { existing, _ in existing }
            )

            let progress = page.progress(returnedCount: response.count)
            nextSearchOffset = progress.nextOffset
            hasNextSearchPage = progress.hasNextPage
            searchElements.append(contentsOf: items.filter { searchElements[id: $0.id] == nil })

            guard searchElements.count == previousCount, hasNextSearchPage else { return }
        }
    }

    @Function(\Action.Cases.getRandomItem)
    private func _getRandomItem() async throws {
        let requestGeneration = generation
        let randomElement: Element?

        if let randomLibrary = library as? any WithRandomElementLibrary<Element, Environment, PageElement> {
            let page = try pageState(offset: 0, pageSize: 1)
            let value = try await randomLibrary.retrieveRandomElement(environment: environment, pageState: page)
            guard !Task.isCancelled, requestGeneration == generation, !isInvalidated else { return }

            try page.userSession.items.validate()
            randomElement = try value.flatMap { try materialize([$0], pageState: page).first }
        } else {
            randomElement = elements.randomElement()
        }

        guard !Task.isCancelled, let randomElement else { return }

        events.send(.gotRandomItem(randomElement))
    }

    private func pageState(offset: Int, pageSize: Int) throws -> LibraryPageState {
        try .init(
            pageOffset: offset,
            pageSize: pageSize,
            userSession: requireUserSession()
        )
    }
}

extension PagingLibraryViewModel: @MainActor Displayable {

    var displayTitle: String {
        library.parent.displayTitle
    }
}

extension PagingLibraryViewModel where Element: LibraryElement {

    var libraryStyleOptions: LibraryStyleOptions {
        library.resolvedLibraryStyleOptions(
            environment: environment,
            elements: displayedElements
        )
    }
}
