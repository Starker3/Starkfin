//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// ElegantFin v26.09.05 design tokens, adapted for tvOS.
enum StarkfinTheme {

    static let backgroundTop = Color(hex: "#1d2635")
    static let backgroundBottom = Color(hex: "#111827")
    static let surface = Color(hex: "#384252")
    static let border = Color(hex: "#47505c")
    static let text = Color(hex: "#d1d5db")
    static let dimText = Color(hex: "#9ca3af")
    static let accent = Color.starkfinDefaultAccent
    static let accentFocused = Color(hex: "#756fe2")
    static let success = Color(hex: "#299a5d")

    static let largeRadius: CGFloat = 20
    static let smallRadius: CGFloat = 12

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
