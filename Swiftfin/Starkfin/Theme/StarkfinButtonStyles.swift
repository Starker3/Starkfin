//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// A touch press: the label shrinks a little and dims while held. No glass or blur. The Apple TV's style of the
/// same name scales on focus instead.
struct StarkfinPressableButtonStyle: ButtonStyle {

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A full-width pill for Starkfin's screens: the prominent one filled with the accent, the other on the surface
/// colour with a border. Replaces the Apple TV's `StarkfinActionLabelStyle(shape: .pill, …)` on touch.
struct StarkfinPillButtonStyle: ButtonStyle {

    @Environment(\.isEnabled)
    private var isEnabled

    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(isProminent ? Color.white : StarkfinTheme.text)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 20)
            .background {
                Capsule()
                    .fill(fill(isPressed: configuration.isPressed))
            }
            .overlay {
                if !isProminent {
                    Capsule()
                        .strokeBorder(StarkfinTheme.border, lineWidth: 1)
                }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private func fill(isPressed: Bool) -> Color {
        guard isProminent else { return StarkfinTheme.surface }

        return isPressed ? StarkfinTheme.accentPressed : StarkfinTheme.accent
    }
}

extension View {

    /// A text field in the Starkfin look: the surface colour, a border, the theme's text colour.
    func starkfinField() -> some View {
        padding(.horizontal, 16)
            .frame(minHeight: 50)
            .foregroundStyle(StarkfinTheme.text)
            .background {
                RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                    .fill(StarkfinTheme.surface)
            }
            .overlay {
                RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                    .strokeBorder(StarkfinTheme.border, lineWidth: 1)
            }
    }
}
