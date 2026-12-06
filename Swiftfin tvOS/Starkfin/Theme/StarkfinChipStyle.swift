//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// ElegantFin-style chip for the Browse filter bar: surface fill with a thin border, accent when
/// selected, white when focused. Solid colours only (upstream's capsule style uses glass/blur).
struct StarkfinChipButtonStyle: ButtonStyle {

    @Environment(\.isFocused)
    private var isFocused

    var isSelected: Bool = false
    /// A season the server doesn't have (NER-986, M3): dimmed, and its text stays dimmer under the focus highlight.
    var isDimmed: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .starkfinChip(isSelected: isSelected, isFocused: isFocused, isPressed: configuration.isPressed, isDimmed: isDimmed)
    }
}

/// The chip look for buttons that carry their selection in `\.isSelected`, like `SelectionTrack`'s.
struct StarkfinSelectionChipButtonStyle: ButtonStyle {

    @Environment(\.isFocused)
    private var isFocused
    @Environment(\.isSelected)
    private var isSelected

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .starkfinChip(isSelected: isSelected && !isFocused, isFocused: isFocused, isPressed: configuration.isPressed)
    }
}

extension EnvironmentValues {

    /// Draws upstream `SelectionTrack`s below this point as Starkfin chips. Off by default.
    @Entry
    var starkfinChipSelectionTrack: Bool = false
}

extension View {

    /// The chip look. Also used directly for `Menu` labels, which track their own focus on tvOS.
    func starkfinChip(isSelected: Bool, isFocused: Bool, isPressed: Bool = false, isDimmed: Bool = false) -> some View {
        modifier(StarkfinChipModifier(isSelected: isSelected, isFocused: isFocused, isPressed: isPressed, isDimmed: isDimmed))
    }
}

private struct StarkfinChipModifier: ViewModifier {

    let isSelected: Bool
    let isFocused: Bool
    let isPressed: Bool
    let isDimmed: Bool

    private var fill: Color {
        if isFocused {
            return .white
        }
        return isSelected ? StarkfinTheme.accent : StarkfinTheme.surface
    }

    private var foreground: Color {
        if isFocused {
            // The normal focus highlight, with dimmer text for a season the server doesn't have (M3).
            return isDimmed ? .black.opacity(0.5) : .black
        }
        if isSelected {
            return .white
        }
        return isDimmed ? StarkfinTheme.dimText : StarkfinTheme.text
    }

    func body(content: Content) -> some View {
        content
            .font(.callout)
            .fontWeight(.semibold)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background {
                // The shadow exists only while focused, so unfocused chips cost no shadow pass.
                // It sits on a shape layer of its own, so the chip keeps its identity and animates.
                if isFocused {
                    RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                        .fill(fill)
                        .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                        .transition(.opacity)
                }

                RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                    .fill(fill)
                    .overlay {
                        RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                            .strokeBorder(StarkfinTheme.border, lineWidth: isFocused || isSelected ? 0 : 1)
                    }
            }
            .scaleEffect(isPressed ? 0.97 : isFocused ? 1.06 : 1)
            // Unfocused, a missing season's chip is dimmed as a whole, chosen or not (M3).
            .opacity(isDimmed && !isFocused ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: isFocused)
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }
}
