//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The Apple TV's chip on touch (its `StarkfinChipButtonStyle` without focus): the surface colour with a thin border,
/// the accent when selected. Browse's filter bar, the season picker and Retry use it.
struct StarkfinChipButtonStyle: ButtonStyle {

    var isSelected = false
    /// A season the server doesn't have (part 3 spec §4b): reduced opacity and the dimmed text colour.
    var isDimmed = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .starkfinChip(isSelected: isSelected, isPressed: configuration.isPressed, isDimmed: isDimmed)
    }
}

extension View {

    /// The chip look, also for `Menu` labels.
    func starkfinChip(isSelected: Bool, isPressed: Bool = false, isDimmed: Bool = false) -> some View {
        modifier(StarkfinChipModifier(isSelected: isSelected, isPressed: isPressed, isDimmed: isDimmed))
    }
}

private struct StarkfinChipModifier: ViewModifier {

    let isSelected: Bool
    let isPressed: Bool
    let isDimmed: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isSelected ? Color.white : isDimmed ? StarkfinTheme.dimText : StarkfinTheme.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background {
                RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                    .fill(isSelected ? StarkfinTheme.accent : StarkfinTheme.surface)
            }
            .overlay {
                RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                    .strokeBorder(StarkfinTheme.border, lineWidth: isSelected ? 0 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius))
            .scaleEffect(isPressed ? 0.97 : 1)
            .opacity(isDimmed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }
}
