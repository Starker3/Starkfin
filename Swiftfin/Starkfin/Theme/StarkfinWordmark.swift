//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The Starkfin mark, then the wordmark, as on the Apple TV (`Swiftfin tvOS/Starkfin/Theme/StarkfinWordmark.swift`).
/// Pre-sized bitmaps from `Scripts/Starkfin/generate-icons.swift --ios`.
struct StarkfinWordmark: View {

    /// Mark height; the name scales with it.
    var height: CGFloat = 44

    var body: some View {
        HStack(spacing: height * 0.3) {
            Image("StarkfinMark")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height)

            Image("StarkfinWordmark")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height * 0.55)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Starkfin"))
    }
}
