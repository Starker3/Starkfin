//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Panel tab: Original and the quality ladder as one row of chips (NER-793). A pick is remembered for
/// the profile (the movie, or the episode's season) and reloads the stream where it is.
struct StarkfinQualitySupplement: VideoPlayerSupplement {

    let id = "starkfin.panel.quality"

    var displayTitle: String {
        PlayerPanelTab.quality.title
    }

    var body: some View {
        StarkfinQualityPanel()
    }
}

/// The chips stay up while the stream reloads after a pick, so the pressed chip keeps focus and one press
/// is enough (NER-807): the selection comes from the session's intent, which carries a pick the moment it
/// is made, and a spinner under the row shows the new stream loading. The row needs no `playbackItem`,
/// which is down for the first part of a reload.
private struct StarkfinQualityPanel: View {

    @Environment(MediaSession.self)
    private var mediaSession

    /// The step the stream is at, or the one just picked.
    private var selected: QualityOption? {
        StarkfinQuality.option(in: mediaSession.intent.configuration)
    }

    /// A pick's new stream is loading. A first load doesn't count, so it never shows "Switching to".
    private var isLoading: Bool {
        mediaSession.starkfinIsReloading
    }

    /// Whether a choice is remembered for the item. Reading it decodes the profile's stored choices, so it
    /// is read when the tab opens and when `memoryState` changes, not on every redraw (NER-866 L6).
    @State
    private var isRemembered = false

    /// What a remembered choice can change with: the item, and a pick, which is remembered once its stream
    /// starts, as its flag clears.
    private var memoryState: MemoryState {
        MemoryState(itemID: mediaSession.item.id, isPicking: mediaSession.intent.configuration.starkfinQualityReload)
    }

    /// What the new stream is loading at; otherwise where the current pick is kept, or that the profile's
    /// setting is playing.
    private var caption: String {
        if isLoading {
            return selected.map { "Switching to \($0.title)" } ?? L10n.playerLoading
        }

        if isRemembered, let key = StarkfinQuality.memoryKey(for: mediaSession.item) {
            return QualityMemory.scope(forKey: key).rememberedCaption
        }

        return "Default (\(StarkfinQuality.defaultTitle))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(PlayerPanelTab.quality.title)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.dimText)

            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    ForEach(QualityLadder.options) { option in
                        Button {
                            // While a stream is still starting (slow to buffer), a pick restarts that load at
                            // the new quality, so a slow start can be stepped down (NER-807).
                            guard option != selected,
                                  mediaSession.canControlPlayback || mediaSession.starkfinIsStartingStream
                            else { return }

                            StarkfinQuality.choose(option, in: mediaSession)
                        } label: {
                            Label(option.title, systemImage: "checkmark")
                                .labelStyle(StarkfinQualityChipLabelStyle(isSelected: option == selected))
                        }
                        .buttonStyle(StarkfinChipButtonStyle(isSelected: option == selected))
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .focusSection()

            HStack(spacing: 12) {
                if isLoading {
                    // The same small spinner as the progress bar's time labels.
                    ProgressView()
                        .scaleEffect(0.6)
                        .frame(width: 28, height: 28)
                }

                Text(verbatim: caption)
            }
            .font(.footnote)
            .foregroundStyle(StarkfinTheme.dimText)
        }
        .onChange(of: memoryState, initial: true) {
            isRemembered = StarkfinQuality.remembered(for: mediaSession.item, userID: mediaSession.userSession.user.id) != nil
        }
        .starkfinPanelContent()
    }
}

private struct MemoryState: Equatable {

    let itemID: String?
    let isPicking: Bool
}

/// A checkmark before the playing quality.
private struct StarkfinQualityChipLabelStyle: LabelStyle {

    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            if isSelected {
                configuration.icon
            }
            configuration.title
        }
    }
}
