//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Solid row with a visible focus state: lighter fill, thin white stroke, slight scale.
/// Apply it to content that sits inside the focusable view (a Button's label, or the content a
/// `.focusable()` follows) so `\.isFocused` is the row's own focus. No blur, no shadow.
struct StarkfinFocusRowStyle: ViewModifier {

    @Environment(\.isFocused)
    private var isFocused

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isFocused ? StarkfinTheme.border : StarkfinTheme.surface,
                in: RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                    .strokeBorder(Color.white, lineWidth: StarkfinFocusBorder.lineWidth)
                    .opacity(isFocused ? 1 : 0)
            }
            .scaleEffect(isFocused ? 1.02 : 1)
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}

extension View {

    func starkfinFocusRow() -> some View {
        modifier(StarkfinFocusRowStyle())
    }
}
