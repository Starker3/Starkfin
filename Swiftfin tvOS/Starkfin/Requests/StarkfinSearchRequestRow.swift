//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// The Search tab's "Not in your library" row (spec 5.7): Seerr movies and shows for the current
/// query, below the library results. Hidden while empty, when Seerr is off, and on any error (spec 6).
/// TMDB's adult titles are always dropped. For a profile with a Max parental rating in Jellyfin, each
/// title's rating is looked up first and only titles at or under the limit show; unrated ones don't (NER-879).
struct StarkfinSearchRequestRow: View {

    /// Typing pauses this long before Seerr is asked.
    static let debounce: Duration = .milliseconds(400)

    @Environment(\.starkfinSeerr)
    private var seerr
    @Environment(\.starkfinSeerrAgeLimit)
    private var ageLimit

    @Router
    private var router
    @Environment(\.starkfinDidOpenSearchResult)
    private var didOpenSearchResult

    @State
    private var results: [SeerrSearchResult] = []
    /// Bumped when a request is sent, so the badges show the new status (NER-989).
    @State
    private var requestsSent = 0

    let query: String
    /// Whether the row shows any titles, for the page's "No Results" line (NER-868 L4).
    @Binding
    var hasResults: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let seerr, results.isNotEmpty {
                Text("Not in your library")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundStyle(StarkfinTheme.text)
                    .edgePadding(.horizontal)

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: EdgeInsets.itemSpacing) {
                        ForEach(results, id: \.rowID) { result in
                            card(result, seerr: seerr)
                        }
                    }
                    .edgePadding(.horizontal)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, results.isEmpty ? 0 : 40)
        .focusSection()
        // A new query cancels the previous task, its sleep and its request: debounce and stale-result
        // cancellation in one. Seerr turning on after the query was typed, or a request sent, also
        // searches again (NER-989).
        .task(id: RowLoad(query: query, hasSeerr: seerr != nil, requestsSent: requestsSent)) {
            await search()
        }
        .onReceive(NotificationCenter.default.publisher(for: .starkfinSeerrRequestSent)) { _ in
            requestsSent += 1
        }
        .onChange(of: seerr != nil && results.isNotEmpty, initial: true) { _, isShowing in
            hasResults = isShowing
        }
    }

    private struct RowLoad: Equatable {
        let query: String
        let hasSeerr: Bool
        let requestsSent: Int
    }

    private func card(_ result: SeerrSearchResult, seerr: SeerrConnection) -> some View {
        StarkfinSeerrPosterCard(
            title: result.displayTitle,
            posterPath: result.posterPath,
            badge: SeerrStatusMapping.searchBadge(mediaStatus: result.mediaInfo?.status)
        ) {
            guard let mediaType = result.type else { return }

            didOpenSearchResult?()
            router.route(to: .starkfinRequestDetail(seerr: seerr, mediaType: mediaType, tmdbID: result.id))
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let seerr, trimmed.isNotEmpty else {
            results = []
            return
        }

        do {
            try await Task.sleep(for: Self.debounce)
            let page = try await seerr.client.search(query: trimmed)
            guard !Task.isCancelled else { return }

            var titles = SeerrSearchFilter.notInLibrary(page.results)
            if let ageLimit {
                titles = await SeerrRatingCache.shared.allowed(titles, limit: ageLimit, client: seerr.client)
                guard !Task.isCancelled else { return }
            }

            results = titles
        } catch is CancellationError {
            // A newer query took over.
        } catch {
            guard !Task.isCancelled else { return }

            results = []
        }
    }
}
