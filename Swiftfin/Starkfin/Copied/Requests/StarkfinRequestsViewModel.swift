//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Requests/StarkfinRequestsViewModel.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// The Requests page's data: one scan of the request list per visit (a few pages at most, see
/// `MyRequestsScan`), filtered to the user's own requests, plus each card's title and poster, fetched
/// as the card appears (the list has neither).
@MainActor
final class StarkfinRequestsViewModel: ObservableObject {

    enum State {
        case loading
        /// The user's requests, and the text to show when there are none.
        case content([SeerrMediaRequest], emptyMessage: String)
        case error(Error)
    }

    @Published
    private(set) var state: State = .loading
    /// Each card's title and poster. Not published: a card keeps the reply in its own state, so each
    /// arrival redraws that card only, not the whole grid (NER-868 L7).
    private var summaries: [String: SeerrMediaDetails] = [:]
    /// The Discover rows that loaded and have titles, in page order (Full profiles only, M6).
    @Published
    private(set) var discoverRows: [(row: SeerrDiscoverRow, titles: [SeerrSearchResult])] = []
    /// True once a Discover fetch finished with nothing to show (every row failed or came back empty).
    @Published
    private(set) var isDiscoverEmpty = false

    let seerr: SeerrConnection
    let showsDiscover: Bool

    private var loadTask: Task<Void, Never>?
    private var discoverTask: Task<Void, Never>?
    private var discoverFetchedAt: Date?
    /// One fetch per title, shared by its cards (a show requested season by season has several). Left
    /// to finish when the page goes (each is capped at `SeerrClient.listTimeout`), so a card still
    /// shows its title when tvOS returns to the page without redrawing it.
    private var summaryTasks: [String: Task<SeerrMediaDetails?, Never>] = [:]

    init(seerr: SeerrConnection, showsDiscover: Bool) {
        self.seerr = seerr
        self.showsDiscover = showsDiscover
    }

    /// Stops the fetches when the page is left.
    func cancelLoading() {
        loadTask?.cancel()
        discoverTask?.cancel()
        discoverTask = nil
    }

    /// Fetches the Discover rows together, at most once per `SeerrDiscoverRules.timeToLive` unless forced.
    /// A row that fails keeps what it showed, or stays hidden. The time is only stamped when every row
    /// loaded, so a failed row is tried again on the next visit.
    func refreshDiscover(force: Bool = false) {
        guard showsDiscover, discoverTask == nil,
              force || SeerrDiscoverRules.needsRefresh(fetchedAt: discoverFetchedAt, now: .now) else { return }

        let client = seerr.client
        discoverTask = Task {
            defer { discoverTask = nil }

            let fetched = await withTaskGroup(of: (SeerrDiscoverRow, [SeerrSearchResult]?).self) { group in
                for row in SeerrDiscoverRow.allCases {
                    group.addTask {
                        let page = try? await client.discover(row)
                        return (row, page.map { SeerrDiscoverRules.titles($0.results) })
                    }
                }

                var results: [SeerrDiscoverRow: [SeerrSearchResult]] = [:]
                var failed = false
                for await (row, titles) in group {
                    if let titles {
                        results[row] = titles
                    } else {
                        failed = true
                    }
                }
                return (results, failed)
            }

            guard !Task.isCancelled else { return }

            let previous = Dictionary(discoverRows.map { ($0.row, $0.titles) }, uniquingKeysWith: { first, _ in first })
            discoverRows = SeerrDiscoverRow.allCases.compactMap { row in
                guard let titles = fetched.0[row] ?? previous[row], titles.isNotEmpty else { return nil }

                return (row, titles)
            }
            isDiscoverEmpty = discoverRows.isEmpty

            if !fetched.1 {
                discoverFetchedAt = .now
            }
        }
    }

    /// Reads the newest requests, page by page, until enough of the user's own are found, the list ends
    /// or the page cap is reached. A failed refresh keeps what's on screen.
    func refresh() {
        loadTask?.cancel()
        loadTask = Task {
            if case .error = state {
                state = .loading
            }

            do {
                var scan = MyRequestsScan(userID: seerr.userID)

                while let skip = scan.nextSkip {
                    let page = try await seerr.client.requests(take: scan.pageSize, skip: skip)
                    guard !Task.isCancelled else { return }

                    scan.add(page: page.results)
                }

                state = .content(scan.requests, emptyMessage: scan.emptyMessage)
            } catch {
                guard !Task.isCancelled else { return }

                if case .content = state {
                    return
                }
                state = .error(error)
            }
        }
    }

    func summary(for request: SeerrMediaRequest) -> SeerrMediaDetails? {
        Self.summaryKey(for: request).flatMap { summaries[$0] }
    }

    /// The title's details, fetched once per session of this page; a card asking while the fetch runs
    /// waits for it. Failures return `nil` and leave the card untitled.
    func loadSummary(for request: SeerrMediaRequest) async -> SeerrMediaDetails? {
        guard let key = Self.summaryKey(for: request),
              let mediaType = request.mediaType,
              let tmdbID = request.media?.tmdbId
        else { return nil }

        if let cached = summaries[key] {
            return cached
        }
        if let running = summaryTasks[key] {
            return await running.value
        }

        let client = seerr.client
        let task = Task {
            try? await client.details(mediaType, tmdbID: tmdbID, timeout: SeerrClient.listTimeout)
        }
        summaryTasks[key] = task

        let details = await task.value
        if summaryTasks[key] == task {
            summaryTasks[key] = nil
        }
        if let details {
            summaries[key] = details
        }
        return details
    }

    private static func summaryKey(for request: SeerrMediaRequest) -> String? {
        guard let type = request.type, let tmdbID = request.media?.tmdbId else { return nil }

        return "\(type)-\(tmdbID)"
    }
}
