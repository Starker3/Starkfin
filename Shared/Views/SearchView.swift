//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import StarkfinKit
import SwiftUI

struct SearchView: View {

    @Default(.Customization.Search.enabledDrawerFilters)
    private var enabledDrawerFilters

    @FocusState
    private var isSearchFocused: Bool

    #if os(tvOS)
    @FocusState
    private var focusedFilter: FilterTrack.FocusTarget?
    #endif

    @State
    private var searchQuery = ""

    #if os(iOS)
    /// Starkfin for iOS: whether the field is active (NER-990). Without the tab's search role, setting
    /// `isSearchFocused` alone no longer starts typing on a second tap of the Search tab; this does.
    @State
    private var isSearchPresented = false
    #endif

    #if os(tvOS)
    /// Starkfin: the queries the field has sent, as the view model stores them (trimmed). The filters echo
    /// each one back a moment later; an echo that's one of these is ignored, so it can't replace letters
    /// or a space typed since.
    @State
    private var starkfinSentQueries: [String] = []

    /// Starkfin: true while the "Not in your library" row shows titles; "No Results" then hides, so it
    /// doesn't sit above a row of results (NER-868 L4).
    @State
    private var starkfinHasRequestResults = false

    /// Starkfin: where a chosen recent search is on its way to its results. Focus then moves on explicitly when they
    /// arrive: the list it was chosen from is gone by then, and the system left focus anywhere (NER-1060).
    private enum StarkfinResultsWait {

        case none
        /// Chosen (the query); the results haven't started loading.
        case chosen(String)
        /// Loading.
        case loading(String)

        var query: String? {
            switch self {
            case .none: nil
            case let .chosen(query), let .loading(query): query
            }
        }
    }

    @State
    private var starkfinResultsWait = StarkfinResultsWait.none
    #endif

    #if os(iOS)
    /// Starkfin for iOS: as on tvOS, true while the "Not in your library" row shows titles; "No results" then hides
    /// (part 3 spec §2).
    @State
    private var starkfinHasRequestResults = false
    #endif

    /// Starkfin: the profile's recent searches on this device (NER-1060).
    @State
    private var searchHistory = SearchHistory()

    /// Starkfin: the suggestions on screen and the profile they belong to (NER-1070). The profile's kept ones show as
    /// soon as Search opens; a fetch only fills them when nothing was kept, and is otherwise kept for the next time
    /// Search opens. Nothing fetched for one profile is shown or kept for another (a Kids profile).
    @State
    private var suggestionsScreen = SearchSuggestionsScreen {
        Container.shared.currentUserSession()?.user.id
    }

    @State
    private var suggestionsTask: Task<Void, Never>?

    @StateObject
    private var focusCoordinator: FocusCoordinator = .init()
    @StateObject
    private var viewModel = SearchViewModel()

    @TabItemSelected
    private var tabItemSelected

    private var historyUserID: String? {
        Container.shared.currentUserSession()?.user.id
    }

    private func loadSearchHistory() {
        guard let id = historyUserID else { return }

        searchHistory = StoredValues[.User.starkfinSearchHistory(id: id)]
    }

    private func storeSearchHistory(_ history: SearchHistory) {
        searchHistory = history

        guard let id = historyUserID else { return }

        StoredValues[.User.starkfinSearchHistory(id: id)] = history
    }

    /// Search opens for a profile (NER-1070): its kept suggestions show at once and fresh ones are fetched quietly.
    /// Only once per profile while the page lives, so coming back to the tab neither fetches again nor swaps them.
    private func loadSuggestionsIfNeeded() {
        guard let session = Container.shared.currentUserSession() else { return }

        let id = session.user.id
        let kept = StoredValues[.User.starkfinSearchSuggestions(id: id)]
        // The policy as this device last read it: at sign-in, or on coming to the foreground when the app's last read
        // is over 24 hours old, so it can be a day or more out of date. It is also read fresh below.
        let knownLimits = ProfileContentLimits(policy: session.user.data.policy)
        guard suggestionsScreen.open(for: id, kept: kept, limits: knownLimits) else { return }

        // Upstream's `getSuggestions()` also loaded the filter drawer's values; its fetch is replaced by the one below,
        // which belongs to the profile it was started for.
        Task {
            await viewModel.filterViewModel.getQueryFilters()
        }

        suggestionsTask?.cancel()
        suggestionsTask = Task {
            guard let titles = try? await Self.fetchSuggestionTitles(session: session), !Task.isCancelled else { return }

            if let toStore = suggestionsScreen.fetched(titles, for: id) {
                StoredValues[.User.starkfinSearchSuggestions(id: id)] = toStore
            }
        }

        // The policy read fresh, on its own: titles kept under other limits hide as soon as it's in, however long the
        // titles fetch takes or if it fails.
        Task {
            guard let user = try? await session.client.send(Paths.getCurrentUser) else { return }

            let limits = ProfileContentLimits(policy: user.value.policy)
            if let toStore = suggestionsScreen.limitsRead(limits, for: id) {
                StoredValues[.User.starkfinSearchSuggestions(id: id)] = toStore
            }
        }
    }

    /// Upstream's suggestions query (`SearchViewModel.getSuggestions`), sent as the given profile: the server picks
    /// them at random and filters them for that profile.
    private static func fetchSuggestionTitles(session: UserSession) async throws -> [String] {
        var parameters = Paths.GetItemsParameters()
        parameters.fields = PosterSubtitleField.itemFields
        parameters.includeItemTypes = [.movie, .series]
        parameters.isRecursive = true
        parameters.limit = SearchSuggestions.limit
        parameters.sortBy = [ItemSortBy.random]
        parameters.userID = session.user.id

        let response = try await session.client.send(Paths.getItems(parameters: parameters))
        return (response.value.items ?? []).map(\.displayTitle)
    }

    /// A result was opened from the search that's showing: it joins the history (NER-1060). Half-typed text never
    /// gets here.
    private func recordSearch() {
        guard viewModel.canSearch, searchQuery.nilIfBlank != nil else { return }

        storeSearchHistory(searchHistory.adding(searchQuery))
    }

    #if os(tvOS)
    /// After a recent search was chosen: once its results are in, focus goes to the first result row, or to the
    /// search field when there are none (NER-1060). Only a load that starts after the choice counts, not the
    /// results of the search before it. The search field's focus is the system's on tvOS, so there `isSearchFocused`
    /// can't move it.
    private func moveFocusToResultsIfNeeded(_ state: ContentGroupViewModel<SearchContentGroupProvider>._State) {
        switch (starkfinResultsWait, state) {
        case let (.chosen(query), .refreshing):
            starkfinResultsWait = .loading(query)

        case (.loading, .content):
            starkfinResultsWait = .none

            if let first = viewModel.itemContentGroupViewModel.groups.first {
                focusCoordinator.focus(first.id)
            } else {
                isSearchFocused = true
            }

        case (.loading, .error):
            starkfinResultsWait = .none

        default:
            break
        }
    }
    #endif

    /// Recent searches above the suggestions while the box is empty, in one column (NER-1069).
    private var emptyBoxView: some View {
        StarkfinSearchEmptyBox(
            history: searchHistory.entries,
            suggestions: suggestionsScreen.titles,
            selectHistory: { entry in
                #if os(tvOS)
                starkfinResultsWait = .chosen(entry)
                #endif
                searchQuery = entry
            },
            removeHistory: { storeSearchHistory(searchHistory.removing($0)) },
            clearHistory: { storeSearchHistory(searchHistory.cleared()) },
            selectSuggestion: { searchQuery = $0 }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                #if os(tvOS)
                if enabledDrawerFilters.isNotEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 20) {
                            FilterTrack(viewModel: viewModel.filterViewModel, types: enabledDrawerFilters, focus: $focusedFilter)
                        }
                    }
                    .scrollClipDisabled()
                    .scrollIndicators(.hidden)
                    .frame(height: 64)
                    .coordinatedFocusScope(
                        $focusedFilter,
                        values: enabledDrawerFilters.map(FilterTrack.FocusTarget.filter) +
                            (viewModel.filterViewModel.hasActiveFilters ? [.reset] : [])
                    )
                    .edgePadding(.horizontal)
                    .padding(.vertical, EdgeInsets.itemSpacing)
                }
                #endif

                ZStack {
                    switch viewModel.state {
                    case .error:
                        viewModel.error.map(ErrorView.init)

                    case .initial:
                        if viewModel.canSearch {
                            if viewModel.isEmpty {
                                #if os(tvOS)
                                if !starkfinHasRequestResults {
                                    Text(L10n.noResults)
                                }
                                #else
                                // Starkfin for iOS: hidden while Seerr's row has titles, as on tvOS (part 3 spec §2).
                                if !starkfinHasRequestResults {
                                    Text(L10n.noResults)
                                }
                                #endif
                            } else {
                                #if os(tvOS)
                                // Starkfin: a few movies and shows share one row (`SearchCombinedRow`).
                                StarkfinSearchResults(
                                    groups: viewModel.itemContentGroupViewModel.groups
                                )
                                #else
                                // Starkfin for iOS: the Apple TV's results, with Starkfin's cards and rows (part 2 spec §2).
                                StarkfinSearchResults(
                                    groups: viewModel.itemContentGroupViewModel.groups
                                )
                                #endif
                            }
                        } else {
                            emptyBoxView
                        }

                    case .searching:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .focusSection()
                // Opening a result, or playing one from its card's menu, saves the search (NER-1060).
                .environment(\.starkfinDidOpenSearchResult) { recordSearch() }

                #if os(tvOS)
                // Starkfin: Seerr's "Not in your library" row below the library results (spec 5.7).
                StarkfinSearchRequestRow(query: searchQuery, hasResults: $starkfinHasRequestResults)
                    .environment(\.starkfinDidOpenSearchResult) { recordSearch() }
                #else
                // Starkfin for iOS: Seerr's "Not in your library" row below the library results (part 3 spec §2).
                StarkfinSearchRequestRow(query: searchQuery, hasResults: $starkfinHasRequestResults)
                    .environment(\.starkfinDidOpenSearchResult) { recordSearch() }
                #endif
            }
        }
        // Starkfin for iOS: on iPad, the results drew under the sidebar.
        #if os(tvOS)
        .ignoresSafeArea(edges: .horizontal)
        #endif
        .scrollIndicators(.hidden)
        .animation(.linear(duration: 0.2), value: viewModel.state)
        .ignoresSafeArea(.keyboard)
        .navigationTitle(L10n.search)
        .toolbarTitleDisplayMode(.inline)
        .searchFocused($isSearchFocused)
        .onReceive(tabItemSelected) { event in
            if event.isRepeat, event.isRoot {
                isSearchFocused = true
                #if os(iOS)
                isSearchPresented = true
                #endif
            }
        }
        // The history is the signed-in profile's: loaded again when the profile changes, and when the page comes
        // back, so a view that outlived a profile switch never shows or writes the previous profile's (NER-1060).
        // Suggestions load from what was kept for the profile, then fetch (NER-1070).
        .task(id: historyUserID) {
            loadSearchHistory()
            loadSuggestionsIfNeeded()
        }
        .onAppear {
            loadSearchHistory()
            loadSuggestionsIfNeeded()
        }
        #if os(tvOS)
        .onChange(of: viewModel.itemContentGroupViewModel.state) { _, state in
            moveFocusToResultsIfNeeded(state)
        }
        #endif
        .onChange(of: searchQuery) {
            #if os(tvOS)
            starkfinSentQueries.append(searchQuery.nilIfBlank ?? "")
            // Typing on from a chosen search leaves focus where the typing is.
            if let waiting = starkfinResultsWait.query, waiting != searchQuery {
                starkfinResultsWait = .none
            }
            #endif
            viewModel.search(query: searchQuery)
        }
        #if os(iOS)
        // Starkfin for iOS: the field always shows at the top, under the title (NER-990). Left to the system, a
        // search tab's field sits in the tab bar on an iPhone, and on iOS 27 needs a tap before it shows.
        .searchable(
            text: $searchQuery,
            isPresented: $isSearchPresented,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: L10n.search
        )
        .starkfinKeepsTabBarWhileSearching()
        #else
        .searchable(
            text: $searchQuery,
            prompt: L10n.search
        )
        #endif
        .environmentObject(focusCoordinator)
        #if os(tvOS)
        .modifier(SearchSafeAreaModifier())
        .onReceive(viewModel.filterViewModel.$currentFilters) { filters in
            // Starkfin: only a query the field didn't send (a filter reset) replaces what's typed. Writing
            // back the field's own, older or trimmed, query dropped letters and spaces typed meanwhile.
            let query = filters.query ?? ""
            if let index = starkfinSentQueries.firstIndex(of: query) {
                starkfinSentQueries.removeFirst(index + 1)
                return
            }

            // Already what the field shows, give or take the spaces the view model trims.
            guard query != (searchQuery.nilIfBlank ?? "") else { return }

            searchQuery = query
        }
        #endif
        #if os(iOS)
        .navigationBarFilterDrawer(
            viewModel: viewModel.filterViewModel,
            types: enabledDrawerFilters
        )
        // Starkfin for iOS: the Starkfin background behind the results (part 2 spec §4).
        .starkfinBackground()
        #endif
    }
}
