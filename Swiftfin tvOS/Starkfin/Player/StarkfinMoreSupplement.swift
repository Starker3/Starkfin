//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Panel tab: playback speed, aspect fill, audio offset and subtitle offset, then Auto Play and Previous
/// Episode when Video Player settings ask for them (NER-902). Each is upstream's own action button (speed menu,
/// aspect toggle, offset sliders, auto play toggle), restyled as Starkfin pills.
struct StarkfinMoreSupplement: VideoPlayerSupplement {

    let actions: [PlayerMoreAction]

    let id = "starkfin.panel.more"

    var displayTitle: String {
        PlayerPanelTab.more.title
    }

    var body: some View {
        StarkfinMorePanel(actions: actions)
    }
}

private struct StarkfinMorePanel: View {

    private typealias ActionButtons = VideoPlayer.PlaybackControls.Toolbar.ActionButtons

    @Environment(VideoPlayer.ViewState.self)
    private var viewState

    @FocusState
    private var focusedAction: PlayerMoreAction?

    let actions: [PlayerMoreAction]

    var body: some View {
        HStack(spacing: 28) {
            ForEach(actions, id: \.self) { action in
                content(for: action)
                    .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: focusedAction == action))
                    .focused($focusedAction, equals: action)
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .menuStyle(.button)
        .starkfinPanelContent()
    }

    @ViewBuilder
    private func content(for action: PlayerMoreAction) -> some View {
        switch action {
        case .playbackSpeed:
            ActionButtons.PlaybackRateMenu()

        case .aspectFill:
            ActionButtons.AspectFill()
                .isSelected(viewState.isVideoEnlarged)

        case .audioOffset:
            // Opens upstream's offset slider in the panel; Menu returns to the overlay.
            ActionButtons.AudioOffset()

        case .subtitleOffset:
            ActionButtons.SubtitleOffset()

        case .autoPlay:
            ActionButtons.AutoPlay()

        case .previousEpisode:
            ActionButtons.PlayPreviousItem()
        }
    }
}
