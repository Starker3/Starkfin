//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Requests/StarkfinStatusBadge.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// A request status badge (part 3 spec §1, §3), as on the Apple TV: solid ElegantFin colours, the surface while
/// waiting, the accent while on its way, success green when available. Touch sizes.
struct StarkfinStatusBadge: View {

    enum Size {
        /// Under a poster card.
        case small
        /// Beside or in place of the Request button: the action pill's height.
        case regular
    }

    /// `StarkfinActionLabelStyle`'s height, so the badge lines up with the Request pill.
    @ScaledMetric(relativeTo: .body)
    private var regularHeight: CGFloat = 46

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize

    let badge: SeerrBadge
    var size: Size = .small

    private var fill: Color {
        switch badge.tone {
        case .neutral: StarkfinTheme.surface
        case .accent: StarkfinTheme.accent
        case .success: StarkfinTheme.success
        }
    }

    private var foreground: Color {
        badge.tone == .neutral ? StarkfinTheme.text : .white
    }

    var body: some View {
        Label(badge.title, systemImage: badge.systemImage)
            .font(size == .small ? .caption2.weight(.semibold) : .body.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .symbolRenderingMode(.monochrome)
            .padding(.horizontal, size == .small ? 8 : 18)
            .padding(.vertical, size == .small ? 3 : 0)
            .frame(minHeight: size == .small ? nil : regularHeight)
            .background(fill, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(StarkfinTheme.border, lineWidth: badge.tone == .neutral ? 1 : 0)
            }
            // Beside the Request button the badge keeps its full width; under a card it truncates to the column, as on
            // the Apple TV, so a long status can't spill into the next column. At the accessibility sizes the regular
            // badge has its own line and truncates to the screen: kept at full width, "Partially available" was wider
            // than an iPhone and pushed the whole page past both edges.
            .fixedSize(horizontal: size == .regular && !dynamicTypeSize.isAccessibilitySize, vertical: false)
            .accessibilityElement(children: .combine)
    }
}
