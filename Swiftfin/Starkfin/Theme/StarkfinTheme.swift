//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// ElegantFin v26.09.05 design tokens for iOS: the Apple TV's colours (`Swiftfin tvOS/Starkfin/Theme/StarkfinTheme.swift`)
/// with touch sizes. Starkfin's own iOS screens use them. The accent also tints Swiftfin's iOS screens (intended); the rest of their look
/// stays until part 2.
enum StarkfinTheme {

    static let backgroundTop = Color(hex: "#1d2635")
    static let backgroundBottom = Color(hex: "#111827")
    static let surface = Color(hex: "#384252")
    static let border = Color(hex: "#47505c")
    static let text = Color(hex: "#d1d5db")
    static let dimText = Color(hex: "#9ca3af")
    static let accent = Color.starkfinDefaultAccent
    static let accentPressed = Color(hex: "#756fe2")
    static let success = Color(hex: "#299a5d")

    static let largeRadius: CGFloat = 16
    static let smallRadius: CGFloat = 10

    /// The Apple TV's card radii (part 2 spec §4, plan ruling R5): posters, people and episode thumbnails.
    static let cardRadius: CGFloat = 12
    /// The Apple TV's larger card radius: landscape cards (Continue Watching, Next Up, Extras).
    static let largeCardRadius: CGFloat = 20

    /// `linear-gradient(0deg, #111827 35%, #1d2635)`: light at the top, dark from 65% down.
    static var backgroundGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: backgroundTop, location: 0),
                .init(color: backgroundBottom, location: 0.65),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

extension View {

    /// Full-screen ElegantFin background behind the view.
    func starkfinBackground() -> some View {
        background {
            StarkfinTheme.backgroundGradient
                .ignoresSafeArea()
        }
    }
}
