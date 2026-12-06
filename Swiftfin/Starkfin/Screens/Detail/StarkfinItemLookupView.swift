//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinItemDetailRoute.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import JellyfinAPI
import StarkfinKit
import SwiftUI

@MainActor
extension NavigationRoute {

    /// An item known only by its id (links, server messages; plan ruling R8): looked up, then the page
    /// `NavigationRoute.item(item:)` would open.
    static func starkfinItemLookup(id: String) -> NavigationRoute {
        NavigationRoute(
            id: "item-\(id)",
            withNamespace: { .push(.zoom(sourceID: "item", namespace: $0)) }
        ) {
            StarkfinItemLookupView(id: id)
        }
    }
}

/// Fetches the item, then shows the Starkfin page for the types the Apple TV handles (`ItemDetailRouting`) or
/// Swiftfin's page for the rest. A failure shows the message with Try again.
struct StarkfinItemLookupView: View {

    @Injected(\.currentUserSession)
    private var userSession

    let id: String

    @State
    private var item: BaseItemDto?
    @State
    private var error: Error?

    private func load() async {
        guard item == nil else { return }
        guard let userSession else {
            error = ErrorMessage("You're signed out. Sign in, then open this link again.")
            return
        }

        do {
            item = try await userSession.getFullItem(id: id).snapshot
            error = nil
        } catch {
            self.error = error
        }
    }

    var body: some View {
        Group {
            if let item {
                StarkfinItemLookupDestination(item: item)
            } else if let error {
                StarkfinInlineError(message: error.localizedDescription) {
                    self.error = nil
                    Task {
                        await load()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .starkfinBackground()
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .starkfinBackground()
            }
        }
        .task {
            await load()
        }
    }
}

private struct StarkfinItemLookupDestination: View {

    let item: BaseItemDto

    var body: some View {
        switch ItemDetailRouting.destination(itemType: item.type?.rawValue, itemID: item.id, seriesID: item.seriesID) {
        case .starkfin:
            StarkfinItemDetailView(provider: StarkfinItemDetailProvider(item: item))

        case let .seriesSeason(seriesID, seasonID):
            StarkfinItemDetailView(
                provider: StarkfinItemDetailProvider(
                    item: BaseItemDto(id: seriesID, name: item.seriesName, type: .series),
                    initialSeasonID: seasonID
                )
            )

        case .upstream:
            ItemView(provider: ItemContentGroupProvider(item: item))
        }
    }
}
