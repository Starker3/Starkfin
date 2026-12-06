//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// A Who's Watching tile (ElegantFin look): the round artwork grows and gets a white ring when
/// focused, with the name below. Use inside a `Button` with `StarkfinPressableButtonStyle`.
/// No glass, blur or shadow (A10X).
struct StarkfinProfileTile<Artwork: View>: View {

    static var ringWidth: CGFloat {
        6
    }

    @Environment(\.isFocused)
    private var isFocused

    let title: String
    let size: CGFloat
    @ViewBuilder
    let artwork: Artwork

    var body: some View {
        VStack(spacing: 24) {
            artwork
                .frame(width: size, height: size)
                // The ring sits just outside the artwork and behind it, so a badge on the artwork (the PIN lock)
                // stays on top of the ring instead of under it.
                .background {
                    if isFocused {
                        Circle()
                            .strokeBorder(Color.white, lineWidth: Self.ringWidth)
                            .padding(-Self.ringWidth)
                    }
                }
                .scaleEffect(isFocused ? 1.1 : 1)

            Text(title)
                .font(.headline)
                .fontWeight(.semibold)
                .lineLimit(1)
                .foregroundStyle(isFocused ? Color.white : StarkfinTheme.dimText)
                .frame(maxWidth: size + 40)
        }
        .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}
