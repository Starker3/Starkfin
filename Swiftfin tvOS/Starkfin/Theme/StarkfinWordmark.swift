//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The Starkfin mark: the app icon's play emblem, then the wordmark. Replaces the Jellyfin logo on the
/// screens before sign-in. A pre-sized bitmap (`Scripts/Starkfin/generate-icons.swift`), no blur.
struct StarkfinWordmark: View {

    /// Mark height; the name scales with it.
    var height: CGFloat = 56

    var body: some View {
        HStack(spacing: height * 0.3) {
            Image("StarkfinMark")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height)

            // `Design/wordmark.png`, sized as on the Top Shelf (`Scripts/Starkfin/generate-icons.swift`).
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
