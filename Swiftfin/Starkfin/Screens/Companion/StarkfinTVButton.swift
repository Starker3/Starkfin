//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// The TV button (iOS part 4 spec §1, C4): SF Symbol `tv` on a dark circle, as the back and profile buttons, always
/// the trailing item at the top right (plan ruling P9 lists the pages). Accent-coloured while connected. It opens the
/// TV list, or the remote while connected (spec §2, plan ruling P7).
struct StarkfinTVButton: View {

    @Environment(\.starkfinCompanion)
    private var companion

    var body: some View {
        if let companion {
            Button {
                companion.sheet = companion.link == nil ? .list : .remote
            } label: {
                Image(systemName: "tv")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(companion.link == nil ? StarkfinTheme.text : StarkfinTheme.accent)
                    // A touch target the size of the back button's (`StarkfinBackButton`), so the corner never moves.
                    .frame(width: 44, height: 44)
                    .background {
                        Circle()
                            .fill(StarkfinTheme.backgroundBottom.opacity(0.8))
                            .overlay {
                                Circle()
                                    .strokeBorder(StarkfinTheme.border, lineWidth: 1)
                            }
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(StarkfinPressableButtonStyle())
            .accessibilityLabel("TV")
            .accessibilityValue(companion.link.map { "Connected to \($0.name)" } ?? "Not connected")
            .accessibilityHint(companion.link == nil ? "Shows the TVs you can play on." : "Opens the remote.")
        }
    }
}

extension View {

    /// The TV button at the top right of a page (C4, plan ruling P9).
    func starkfinTVButton() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                StarkfinTVButton()
            }
            .starkfinOwnBackground()
        }
    }
}
