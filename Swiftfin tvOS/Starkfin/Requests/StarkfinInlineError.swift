//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Spec 6: an inline message with Try again, in Starkfin's solid chip style (upstream's
/// `ErrorView` uses a glass button).
struct StarkfinInlineError: View {

    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 30) {
            Text(message)
                .font(.callout)
                .foregroundStyle(StarkfinTheme.dimText)
                .multilineTextAlignment(.center)
                .lineLimit(3)

            Button("Try again", action: retry)
                .buttonStyle(StarkfinChipButtonStyle())
        }
        .frame(maxWidth: 900)
        .focusSection()
    }
}
