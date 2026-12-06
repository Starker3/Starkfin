//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Theme/StarkfinActionStyle.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import SwiftUI

/// The detail page's actions on touch (the Apple TV's `StarkfinActionLabelStyle` without focus): a wide pill for
/// Play, round buttons for the rest. The accent when on (`\.isSelected`, which upstream's Watched and Favourite set) or
/// prominent, the surface colour otherwise. Round buttons keep their title for VoiceOver.
struct StarkfinActionLabelStyle: LabelStyle {

    enum Shape {
        case pill
        case circle
    }

    @Environment(\.isSelected)
    private var isSelected

    @ScaledMetric(relativeTo: .body)
    private var size: CGFloat = 46

    let shape: Shape
    var isProminent = false

    private var fill: Color {
        isSelected || isProminent ? StarkfinTheme.accent : StarkfinTheme.surface
    }

    private var foreground: Color {
        isSelected || isProminent ? .white : StarkfinTheme.text
    }

    func makeBody(configuration: Configuration) -> some View {
        Group {
            switch shape {
            case .pill:
                HStack(spacing: 8) {
                    configuration.icon
                    configuration.title
                }
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: size)
                .background(fill, in: Capsule())

            case .circle:
                Label(configuration)
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(width: size, height: size)
                    .background(fill, in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(StarkfinTheme.border, lineWidth: isSelected || isProminent ? 0 : 1)
                    }
                    // The title already says the state ("Mark as played", "Remove from favorites"); VoiceOver
                    // shouldn't also read "Selected".
                    .accessibilityRemoveTraits(.isSelected)
            }
        }
        .foregroundStyle(foreground)
        .symbolRenderingMode(.monochrome)
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }
}
