//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Press feedback only. Focus visuals come from `StarkfinActionLabelStyle`, so buttons and menus
/// look the same (tvOS menus don't pass focus to a `ButtonStyle`).
struct StarkfinPressableButtonStyle: ButtonStyle {

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// The detail page's action buttons (spec 5.4): a wide pill for Play, round icon buttons for the rest.
/// Solid ElegantFin colours, no glass or blur (A10X). White when focused, accent when on
/// (`\.isSelected`, which upstream's Watched and Favourite buttons set), surface otherwise. Round buttons
/// keep their title for VoiceOver.
struct StarkfinActionLabelStyle: LabelStyle {

    enum Shape {
        case pill
        case circle
    }

    @Environment(\.isSelected)
    private var isSelected

    let shape: Shape
    let isFocused: Bool
    /// Accent fill even when off, for the primary action.
    var isProminent: Bool = false
    /// The round button's diameter; the icon scales with it. The player's buttons are smaller.
    var circleSize: CGFloat = 80

    private var fill: Color {
        if isFocused {
            return .white
        }
        return isSelected || isProminent ? StarkfinTheme.accent : StarkfinTheme.surface
    }

    private var foreground: Color {
        if isFocused {
            return .black
        }
        return isSelected || isProminent ? .white : StarkfinTheme.text
    }

    func makeBody(configuration: Configuration) -> some View {
        Group {
            switch shape {
            case .pill:
                HStack(spacing: 14) {
                    configuration.icon
                    configuration.title
                }
                .font(.callout)
                .fontWeight(.semibold)
                .lineLimit(1)
                .padding(.horizontal, 40)
                .frame(minWidth: 280, minHeight: 80)
                .background(fill, in: Capsule())
                .background {
                    // Focused-only shadow layer: no offscreen shadow pass on idle buttons (A10X).
                    if isFocused {
                        Capsule()
                            .fill(fill)
                            .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                    }
                }

            case .circle:
                // The whole Label, icon only, not just its icon: the title stays for VoiceOver ("Mark as played",
                // "Remove from favorites"), as on iOS (NER-994).
                Label(configuration)
                    .labelStyle(.iconOnly)
                    .font(.system(size: circleSize * 0.375, weight: .semibold))
                    .frame(width: circleSize, height: circleSize)
                    .background(fill, in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(StarkfinTheme.border, lineWidth: isFocused || isSelected ? 0 : 1)
                    }
                    .background {
                        if isFocused {
                            Circle()
                                .fill(fill)
                                .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                        }
                    }
                    // The title already says the state; VoiceOver shouldn't also read "Selected".
                    .accessibilityRemoveTraits(.isSelected)
            }
        }
        .foregroundStyle(foreground)
        .symbolRenderingMode(.monochrome)
        .scaleEffect(isFocused ? 1.08 : 1)
        .animation(.easeOut(duration: 0.12), value: isFocused)
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }
}
