//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Home/StarkfinHeroDetails.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Foundation
import JellyfinAPI

/// Full items for the hero, fetched once per item after focus settles. If a fetch fails, the
/// hero keeps showing the row's partial item (spec 6: no error UI for decorative content).
final class StarkfinHeroDetails: ViewModel {

    private static let maximumCachedItems = 60

    /// Entries are retained so the shared item store keeps the full items alive.
    @Published
    private(set) var entries: [String: ItemEntry] = [:]

    /// IDs being fetched, so the default item and a settled focus on it don't fetch twice.
    private var inFlight: Set<String> = []

    /// `nil` once the record is invalidated, so the hero falls back to the row's partial item.
    func fullItem(for item: BaseItemDto) -> BaseItemDto? {
        item.id.flatMap { entries[$0]?.value }
    }

    func load(_ item: BaseItemDto) async {
        guard let id = item.id, entries[id] == nil, !inFlight.contains(id), let userSession else { return }

        inFlight.insert(id)
        defer { inFlight.remove(id) }

        do {
            let entry = try await userSession.getFullItem(item)

            if entries.count >= Self.maximumCachedItems {
                entries.removeAll()
            }
            entries[id] = entry
        } catch {
            logger.debug("Hero details unavailable for \(id): \(error.localizedDescription)")
        }
    }
}
