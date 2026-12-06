//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The swipe-down panel (spec 5.5): Audio & Subtitles, Episodes (series) and More.
///
/// Each tab is an upstream `VideoPlayerSupplement`, so upstream's supplement container does the
/// presenting, the tab row, focus hand-off and Menu-to-close. `ViewState.supplements` returns these
/// on tvOS through a one-line hook.
enum StarkfinPlayerPanel {

    /// The tab row is part of the panel, so it is see-through until the panel opens or a tab is
    /// focused. It stays focusable: swiping down from the progress bar lands on it and opens the panel.
    static let restingTabOpacity: Double = 0.01

    /// The tabs for the item in hand, or `nil` where upstream decides: live TV, and after a stream failed.
    /// The tabs are up while a stream starts, so a swipe down opens the panel at once on a slow start
    /// (NER-845), and stay up while the item reloads after a Quality pick or a track change, so the panel
    /// and its focus survive the reload instead of vanishing until the new stream is ready (NER-807).
    @MainActor
    static func supplements(for mediaSession: MediaSession) -> [any VideoPlayerSupplement]? {
        guard !mediaSession.item.isLiveStream, let context = PlayerContext(panelFor: mediaSession) else { return nil }

        return PlayerControlsPlan.panelTabs(for: context).compactMap { tab -> (any VideoPlayerSupplement)? in
            switch tab {
            case .audioAndSubtitles:
                StarkfinTracksSupplement()
            case .episodes:
                mediaSession.queue.map { StarkfinEpisodesSupplement(queue: $0) }
            case .quality:
                StarkfinQualitySupplement()
            case .more:
                StarkfinMoreSupplement(actions: PlayerControlsPlan.moreActions(for: context))
            }
        }
    }
}

/// Panel content inset: the edge padding plus a gap under the tab row.
extension View {

    func starkfinPanelContent() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .edgePadding(.horizontal)
            .padding(.top, 30)
            .focusSection()
    }
}
