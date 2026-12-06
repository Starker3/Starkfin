//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Upstream's Skip Intro / Skip Credits buttons, restyled (spec 5.5): an accent pill, white when
/// focused. Solid colours only; the shadow is drawn only while focused.
struct StarkfinSkipButtonStyle: ButtonStyle {

    @Environment(\.isFocused)
    private var isFocused
    @Environment(\.isEnabled)
    private var isEnabled
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .fontWeight(.semibold)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(isFocused ? Color.black : Color.white)
            .padding(.horizontal, 32)
            .padding(.vertical, 18)
            .background {
                if isFocused {
                    Capsule()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                }
            }
            .background(isFocused ? Color.white : StarkfinTheme.accent, in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : isFocused && !reduceMotion ? 1.08 : 1)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.12), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
