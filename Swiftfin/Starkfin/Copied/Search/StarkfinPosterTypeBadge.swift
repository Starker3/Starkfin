//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Search/StarkfinPosterTypeBadge.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit
import SwiftUI

extension EnvironmentValues {

    /// Badges upstream `PosterButton`s below this point with their type ("Movie", "TV show"). Set by
    /// Search's combined row (`StarkfinSearchResults`). Off by default.
    @Entry
    var starkfinPosterTypeBadge: Bool = false
}

extension View {

    /// Apply to a poster image, inside the button's label, so the badge lifts with it. Draws nothing
    /// unless `\.starkfinPosterTypeBadge` is on.
    func starkfinPosterTypeBadge(for item: some Poster) -> some View {
        modifier(StarkfinPosterTypeBadge(item: item))
    }
}

struct StarkfinPosterTypeBadge<Item: Poster>: ViewModifier {

    @Environment(\.starkfinPosterTypeBadge)
    private var isEnabled

    let item: Item

    private var title: String? {
        let itemType = (item as? ItemEntry)?.snapshot.type ?? (item as? BaseItemDto)?.type
        return SearchCombinedRow.badge(forItemType: itemType?.rawValue)
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if isEnabled, let title {
                    Text(title)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.75), in: Capsule())
                        .padding(10)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}
