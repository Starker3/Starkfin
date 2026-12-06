//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Panel tab: the current season's episodes. This is upstream's queue view over its
/// `EpisodeMediaPlayerQueue` (current episode marked, selecting one plays it), retitled, with
/// Starkfin's focus border and a Starkfin error message instead of upstream's material card.
struct StarkfinEpisodesSupplement: VideoPlayerSupplement {

    let queue: any MediaPlayerQueue

    let id = "starkfin.panel.episodes"

    var displayTitle: String {
        PlayerPanelTab.episodes.title
    }

    var body: some View {
        StarkfinEpisodesPanel(queue: queue)
    }
}

private struct StarkfinEpisodesPanel: View {

    let queue: any MediaPlayerQueue

    var body: some View {
        switch queue.state {
        case .error:
            VStack(alignment: .leading, spacing: 24) {
                Text("Couldn't load episodes.")
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.text)

                Button("Try again", systemImage: "arrow.clockwise") {
                    queue.refresh()
                }
                .buttonStyle(StarkfinChipButtonStyle())
            }
            .starkfinPanelContent()

        case .initial, .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 60)

        case .content:
            MediaQueueView(queue: queue)
                // The supplement container is `.isOverComplexContent`, which makes upstream's
                // poster fill a live material. Drop it so no blur sits over the video.
                    .removingViewContext(.isOverComplexContent)
                    .padding(.top, 20)
                    .environment(\.starkfinFocusBorder, true)
        }
    }
}
