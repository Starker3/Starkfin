//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// A page that failed (part 2 spec §4): the message in full and Try again, in the chip style, as the Apple TV's
/// `StarkfinInlineError` (without its focus section). Part 3 reuses this name; it doesn't copy the Apple TV's file.
struct StarkfinInlineError: View {

    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(StarkfinTheme.dimText)
                .accessibilityHidden(true)

            Text(message)
                .font(.body)
                .foregroundStyle(StarkfinTheme.text)
                .multilineTextAlignment(.center)

            Button("Try again", action: retry)
                .buttonStyle(StarkfinChipButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: 520)
    }
}

/// A row whose fetch failed (part 2 spec §4): its title, a short message and Retry. The rest of the page carries on.
struct StarkfinRowError: View {

    let title: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(StarkfinTheme.text)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
                Text("This row didn't load.")
                    .font(.subheadline)
                    .foregroundStyle(StarkfinTheme.dimText)

                Button(L10n.retry, action: retry)
                    .buttonStyle(StarkfinChipButtonStyle())
            }
        }
        .padding(.horizontal, EdgeInsets.edgePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
