//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

extension EnvironmentValues {

    /// Turns on Starkfin's focus border for cards below this point, including upstream
    /// `PosterButton` rows. Off by default so upstream screens keep their look.
    @Entry
    var starkfinFocusBorder: Bool = false
}

extension View {

    /// ElegantFin `cardHoverBorderColor` (spec 4): a thin white border on the focused card, on top of
    /// the native tvOS lift. Apply it inside a button's label, on the card image, so it lifts with it.
    /// Draws nothing unless `\.starkfinFocusBorder` is on.
    func starkfinFocusBorder(cornerRadius: CGFloat = StarkfinFocusBorder.cornerRadius) -> some View {
        modifier(StarkfinFocusBorder(cornerRadius: cornerRadius))
    }
}

struct StarkfinFocusBorder: ViewModifier {

    /// Matches the corner of tvOS's lifted card image.
    static let cornerRadius: CGFloat = 12
    static let lineWidth: CGFloat = 3

    @Environment(\.isFocused)
    private var isFocused
    @Environment(\.starkfinFocusBorder)
    private var isEnabled

    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay {
                // The stroke exists only while focused, so idle cards add no layer (A10X).
                ZStack {
                    if isEnabled && isFocused {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.white, lineWidth: Self.lineWidth)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.12), value: isFocused)
                .allowsHitTesting(false)
            }
    }
}
