//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// A request status badge (spec 5.7). Solid ElegantFin colours: surface while waiting, accent while
/// on its way, success green when available.
struct StarkfinStatusBadge: View {

    enum Size {
        /// Under a poster card.
        case small
        /// In place of the Request button: the same height as the action pill.
        case regular
    }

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
            .font(size == .small ? .caption2 : .callout)
            .fontWeight(.semibold)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .symbolRenderingMode(.monochrome)
            .padding(.horizontal, size == .small ? 14 : 40)
            .padding(.vertical, size == .small ? 6 : 0)
            .frame(minHeight: size == .small ? nil : 80)
            .background(fill, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(StarkfinTheme.border, lineWidth: badge.tone == .neutral ? 1 : 0)
            }
            .accessibilityElement(children: .combine)
    }
}
