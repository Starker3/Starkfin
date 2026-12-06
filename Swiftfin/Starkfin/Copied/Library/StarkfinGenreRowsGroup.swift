//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Library/StarkfinGenreRowsGroup.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Combine
import JellyfinAPI
import StarkfinKit
import SwiftUI

/// For You's genre rows. The page's other rows show at once; when the server is still being asked for
/// genre counts (`StarkfinGenreLoader.Ranking.counting`) these arrive later. Hides when no genre row
/// has items.
struct StarkfinGenreRowsGroup: ContentGroup {

    let id: String
    let viewModel: StarkfinGenreRowsViewModel

    var _shouldBeResolved: Bool {
        viewModel.hasContent
    }

    func body(with viewModel: StarkfinGenreRowsViewModel) -> some View {
        StarkfinGenreRowsView(viewModel: viewModel)
    }
}

/// Keeps a library's genre rows across page rebuilds (NER-823). The provider is a struct that gets
/// copied, so the view model lives in here, made on first use.
final class StarkfinGenreRowsHolder {

    var viewModel: StarkfinGenreRowsViewModel?
}

private struct StarkfinGenreRowsView: View {

    @ObservedObject
    var viewModel: StarkfinGenreRowsViewModel

    var body: some View {
        // iOS: Starkfin rows with `StarkfinGroupStack`'s spacing, not upstream's poster rows; nothing to focus (part 2
        // plan ruling R1). Empty rows are left out, as the page leaves out empty groups.
        VStack(alignment: .leading, spacing: StarkfinGroupStack.spacing) {
            ForEach(viewModel.rows.filter(\._shouldBeResolved), id: \.id) { row in
                row.starkfinRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

@MainActor
final class StarkfinGenreRowsViewModel: ViewModel, WithRefresh {

    /// Upstream's background page refresh (`ContentGroupViewModel`) fetches only the rows that need it.
    struct Background: WithRefresh {

        weak var viewModel: StarkfinGenreRowsViewModel?

        func refresh() {
            Task { await refresh() }
        }

        func refresh() async {
            await viewModel?.refreshRows()
        }
    }

    @Published
    private(set) var rows: [PosterGroup<ItemLibrary>] = []

    var background: Background {
        get { Background(viewModel: self) }
        set {}
    }

    private let makeRow: @MainActor (String) -> PosterGroup<ItemLibrary>
    private var ranking: StarkfinGenreLoader.Ranking = .ready([])
    /// When each row last fetched items. A row whose last fetch failed or came back empty isn't in
    /// here, so it's fetched again (`GenreRowsCache.rowPlan`).
    private var fetchedAt: [String: Date] = [:]
    private var loadTask: Task<Void, Never>?
    private var isLoading = false
    private var rowObservations = Set<AnyCancellable>()

    init(makeRow: @escaping @MainActor (String) -> PosterGroup<ItemLibrary>) {
        self.makeRow = makeRow

        super.init()
    }

    deinit {
        loadTask?.cancel()
    }

    /// At least one genre row has items. Empty rows hide themselves, as everywhere else.
    var hasContent: Bool {
        rows.contains { $0.viewModel.elements.isNotEmpty }
    }

    /// The ranking the next refresh shows. Rows already loaded for a genre in it are kept.
    func update(ranking: StarkfinGenreLoader.Ranking) {
        self.ranking = ranking
    }

    /// With the counts still being fetched this returns at once, so the page's other rows don't wait
    /// for them (upstream's page refresh awaits every group's refresh). A known ranking loads its new
    /// rows with the page, as the other rows do.
    func refresh() {
        load()
    }

    func refresh() async {
        load()

        if case .ready = ranking {
            await loadTask?.value
        }
    }

    /// A background refresh while rows are still loading leaves that load to finish rather than
    /// starting over.
    private func refreshRows() async {
        guard !isLoading else { return }

        load()
        await loadTask?.value
    }

    private func load() {
        loadTask?.cancel()
        isLoading = true

        let ranking = ranking
        loadTask = Task { [weak self] in
            let genres: [String]

            switch ranking {
            case let .ready(names):
                genres = names

            case let .counting(task):
                do {
                    genres = try await task.value
                } catch {
                    self?.logger.debug("Genre rows unavailable: \(error.localizedDescription)")
                    if !Task.isCancelled {
                        self?.isLoading = false
                    }
                    return
                }
            }

            guard let self, !Task.isCancelled else { return }

            await apply(genres)

            if !Task.isCancelled {
                isLoading = false
            }
        }
    }

    /// Keeps the rows that are still ranked and fresh, fetches new and expired ones (expired ones in
    /// place, so an unchanged row keeps its view), and drops the rest.
    private func apply(_ genres: [String]) async {
        let plan = GenreRowsCache.rowPlan(ranking: genres, fetchedAt: fetchedAt, now: .now)
        let existing = Dictionary(rows.map { ($0.displayTitle, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = plan.genres.map { existing[$0] ?? makeRow($0) }

        if plan.fetch.isNotEmpty {
            let fetching = rows.filter { plan.fetch.contains($0.displayTitle) }

            // A failed fetch leaves a row's items as they were, so only a row whose items were replaced
            // counts as fetched. (Upstream's `error` isn't cleared by a later success.)
            var replaced = Set<String>()
            let watches = fetching.map { row in
                row.viewModel
                    .$elements
                    .dropFirst()
                    .sink { _ in
                        replaced.insert(row.displayTitle)
                    }
            }

            await withTaskGroup(of: Void.self) { group in
                for row in fetching {
                    let isNew = existing[row.displayTitle] == nil

                    group.addTask {
                        if isNew {
                            await row.viewModel.refresh()
                        } else {
                            await row.viewModel.background.refresh()
                        }
                    }
                }
            }

            watches.forEach { $0.cancel() }

            guard !Task.isCancelled else { return }

            let now = Date.now
            for row in fetching {
                let isFetched = replaced.contains(row.displayTitle) && row.viewModel.elements.isNotEmpty
                fetchedAt[row.displayTitle] = isFetched ? now : nil
            }
        }

        fetchedAt = fetchedAt.filter { plan.genres.contains($0.key) }

        guard rows.map(\.id) != self.rows.map(\.id) else { return }

        // A row changing later (a store refresh emptying it) changes `hasContent` too.
        rowObservations.removeAll()
        for row in rows {
            row.viewModel
                .objectWillChange
                .sink { [weak self] _ in
                    self?.objectWillChange.send()
                }
                .store(in: &rowObservations)
        }

        self.rows = rows
    }
}
