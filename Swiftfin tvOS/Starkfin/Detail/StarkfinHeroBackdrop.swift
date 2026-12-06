//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The detail pages' full-bleed backdrop (spec 4, 5.4, 5.7): display-size art with a left-side
/// scrim and an opaque fade into the page background. Gradients only, no blur or mask (A10X).
/// A failed image leaves the background gradient showing (spec 6).
struct StarkfinHeroBackdrop: View {

    let sources: [ImageSource]

    var body: some View {
        ImageView(sources)
            .placeholder { _ in
                Color.clear
            }
            .failure {
                // Spec 6: a failed backdrop falls back to the background gradient.
                Color.clear
            }
            // `ImageView` keeps its sources from init: rebuild it when the item's art changes
            // (e.g. the full item replacing the partial one, or a request's details arriving).
            // Keyed on the URLs only: a blur hash arriving for the same art must not reload it.
            .id(sources.map(\.url))
            .aspectRatio(contentMode: .fill)
            .containerRelativeFrame([.horizontal, .vertical])
            .clipped()
            .overlay {
                // Keeps the text readable over bright art.
                LinearGradient(
                    stops: [
                        .init(color: StarkfinTheme.backgroundBottom.opacity(0.9), location: 0),
                        .init(color: StarkfinTheme.backgroundBottom.opacity(0), location: 0.65),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .overlay {
                // Opaque fade into the page background (no .mask: A10X offscreen pass).
                LinearGradient(
                    stops: [
                        .init(color: StarkfinTheme.backgroundBottom.opacity(0), location: 0.55),
                        .init(color: StarkfinTheme.backgroundBottom, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
