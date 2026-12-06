//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// A Who's Watching tile on touch: the round artwork with the name below. Use inside a `Button` with
/// `StarkfinPressableButtonStyle`. The Apple TV's tile (`Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileTile.swift`)
/// grows and rings on focus; here the press does that work.
struct StarkfinProfileTile<Artwork: View>: View {

    let title: String
    let size: CGFloat
    @ViewBuilder
    let artwork: Artwork

    var body: some View {
        VStack(spacing: 10) {
            artwork
                .frame(width: size, height: size)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(StarkfinTheme.text)
                .frame(maxWidth: size + 16)
        }
        .contentShape(Rectangle())
    }
}
