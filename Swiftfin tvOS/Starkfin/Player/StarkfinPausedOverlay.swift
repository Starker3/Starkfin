//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

/// The tvOS player overlay (spec 5.5), all at the bottom: one row with the title line on the left
/// and the Play from beginning (NER-1044), Subtitles, Audio and Next Episode buttons on the right, then the progress bar with
/// elapsed time and time left, just inside the bottom safe area.
///
/// Hosted by upstream's `PlaybackControls`, which keeps press handling (seek, speed boost,
/// play/pause), scrubbing and the close alert. The OSD gradient sits under the video's overlay
/// layer (`StarkfinOSDGradients`), so nothing here draws over the video except the controls.
struct StarkfinPausedOverlay: View {

    @Environment(VideoPlayer.ViewState.self)
    private var viewState
    @Environment(MediaSession.self)
    private var mediaSession

    /// Whether the PiP focus anchor (a dot, or a bottom strip with subtitles on) is in the view hierarchy. It only
    /// shows briefly after the controls hide.
    @State
    private var showsPiPFocusAnchor = false
    /// Whether the anchor is the tall bottom strip, decided when the controls hide or when subtitles turn on or off
    /// while they're hidden (from the phone, say).
    @State
    private var anchorCoversSubtitles = false
    /// Whether Skip Intro / Skip Credits is on screen (outside this overlay).
    @State
    private var isPresentingOverlayActions = false

    /// Live TV keeps upstream's own controls; only on-demand playback gets Starkfin's buttons.
    @ViewBuilder
    private var buttons: some View {
        if mediaSession.item.isLiveStream {
            VideoPlayer.PlaybackControls.Toolbar.ActionButtons()
        } else {
            StarkfinPlayerButtons()
        }
    }

    /// Whether a subtitle track is chosen. Skip-back replay captions don't count, so PiP doesn't jump on every skip.
    private var subtitlesOn: Bool {
        (mediaSession.playbackItem?.selectedSubtitleStreamIndex ?? -1) >= 0
    }

    var body: some View {
        let chrome = PlayerChrome.visibility(for: viewState)
        let isHidden = !chrome.showsControls && !chrome.showsProgress && !isPresentingOverlayActions

        overlay(chrome)
            .background {
                StarkfinOverlayActionsPresence(isPresenting: $isPresentingOverlayActions)
            }
            // Show the anchor when the controls and the skip buttons have all gone, then take it away. Once tvOS has
            // placed PiP clear of the focused anchor, PiP stays there when it goes. The anchor staying in place for the whole
            // playback came with the app using about three times the CPU and its reported position falling
            // behind the picture (NER-916), so it only stays long enough to place PiP. Subtitles turning on or off
            // while the controls are hidden brings it back, so PiP moves at once (NER-1052).
            .task(id: PiPAnchorTrigger(isHidden: isHidden, subtitlesOn: subtitlesOn)) {
                anchorCoversSubtitles = subtitlesOn
                showsPiPFocusAnchor = isHidden
                guard isHidden else { return }

                try? await Task.sleep(for: StarkfinPiPFocusAnchor.lifetime)
                guard !Task.isCancelled else { return }

                showsPiPFocusAnchor = false
            }
    }

    /// Subtitles keep clear of the title line and the progress bar while they show (NER-1084).
    private func reportControlsTop(_ keyPath: WritableKeyPath<VideoPlayer.ViewState.ControlsTops, CGFloat?>, _ minY: CGFloat) {
        guard viewState.controlsTops[keyPath: keyPath] != minY else { return }

        viewState.controlsTops[keyPath: keyPath] = minY
    }

    private func overlay(_ chrome: PlayerChromeVisibility) -> some View {
        VStack(alignment: .leading, spacing: StarkfinPlayerLayout.rowSpacing) {
            HStack(alignment: .center, spacing: 40) {
                StarkfinPlayerTitleView(item: mediaSession.item)

                buttons
                    .fixedSize()
                    .enabled(chrome.showsControls)
            }
            .isVisible(chrome.showsControls)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY in
                reportControlsTop(\.controls, minY)
            }

            StarkfinPlaybackProgress()
                .fixedSize(horizontal: false, vertical: true)
                .isVisible(chrome.showsProgress)
                .enabled(chrome.showsProgress)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY in
                    reportControlsTop(\.progress, minY)
                }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        // Just after the controls hide, focus rests on an invisible anchor. tvOS keeps a system Picture in Picture
        // window (a Home camera) clear of the focused view: with nothing focused it parked half way up the
        // screen, and with a strip along the bottom it rested above the strip. With subtitles off the anchor is
        // a dot in the middle, clear of every corner, so PiP sits as low as tvOS normally puts it (NER-892,
        // owner). With a subtitle track on, the dot let PiP drop over the subtitles, so the anchor is a strip
        // along the bottom tall enough to cover them and PiP rests above it (NER-1052).
        // The overlay's alignment places the anchor, so its focusable frame stays only as big as the anchor itself.
        .overlay(alignment: anchorCoversSubtitles ? .bottom : .center) {
            if showsPiPFocusAnchor, !chrome.showsControls, !chrome.showsProgress, !isPresentingOverlayActions {
                StarkfinPiPFocusAnchor(coversSubtitles: anchorCoversSubtitles)
            }
        }
    }
}

/// Where the overlay sits (1080p points). Upstream's container reads these on tvOS.
enum StarkfinPlayerLayout {

    /// Screen bottom to the bottom of the progress bar's time labels: just inside the 60 pt bottom
    /// safe area, as in the Apple TV app (was 120).
    static let controlsBottomInset: CGFloat = 70

    /// Skip Intro / Skip Credits rest on the safe area (`EdgeInsets.edgePadding` up). When one shows
    /// with the progress bar, the bar moves up to leave this gap; with none, the bar keeps its place.
    static var overlayActionsGap: CGFloat {
        controlsBottomInset - EdgeInsets.edgePadding
    }

    /// How far the closed panel reaches up from the screen bottom. Its see-through tab row starts
    /// half an edge padding lower, right under the progress bar, so swiping down from the bar still
    /// lands on it (spec 5.5).
    static var restingPanelOffset: CGFloat {
        controlsBottomInset + EdgeInsets.edgePadding / 2
    }

    /// Between the title-and-buttons row and the progress bar.
    static let rowSpacing: CGFloat = 26

    /// The round Play from beginning, Subtitles, Audio and Next Episode buttons (detail page buttons are 80).
    static let buttonSize: CGFloat = 66
    static let buttonSpacing: CGFloat = 22
}

/// One line above the progress bar: "Game of Thrones" in bold, then "S8:E3 · The Long Night"
/// smaller and dimmer on the same baseline; a movie's name, then its year. The secondary part
/// truncates first, then the title.
struct StarkfinPlayerTitleView: View {

    let item: BaseItemDto

    var body: some View {
        let title = PlayerTitle(item: item)

        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(title.title)
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .layoutPriority(1)

            if let subtitle = title.subtitle {
                Text(subtitle)
                    .font(.callout)
                    .fontWeight(.medium)
                    .foregroundStyle(StarkfinTheme.text)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Exactly the icon buttons `PlayerControlsPlan` allows. Each is upstream's own action button
/// (its menu, pickers and behaviour), restyled with Starkfin's round button look.
struct StarkfinPlayerButtons: View {

    private typealias ActionButtons = VideoPlayer.PlaybackControls.Toolbar.ActionButtons
    private typealias Focus = VideoPlayer.ViewState.Focus

    @Environment(MediaSession.self)
    private var mediaSession

    @FocusState
    private var focusedButton: String?

    var body: some View {
        let buttons = PlayerControlsPlan.overlayButtons(for: PlayerContext(mediaSession: mediaSession))

        HStack(spacing: StarkfinPlayerLayout.buttonSpacing) {
            ForEach(buttons, id: \.self) { button in
                let focusID = Focus.action(button.rawValue)

                content(for: button)
                    .labelStyle(
                        StarkfinActionLabelStyle(
                            shape: .circle,
                            isFocused: focusedButton == focusID,
                            circleSize: StarkfinPlayerLayout.buttonSize
                        )
                    )
                    .coordinatedFocus(focusID, selection: $focusedButton)
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .menuStyle(.button)
        .focusSection()
    }

    @ViewBuilder
    private func content(for button: PlayerOverlayButton) -> some View {
        switch button {
        case .startOver:
            StarkfinStartOverButton()
        case .subtitles:
            ActionButtons.Subtitles()
        case .audio:
            ActionButtons.Audio()
        case .nextEpisode:
            StarkfinNextButton()
        }
    }
}

/// Play from beginning (NER-1044): back to 0:00 and play, as upstream's Info tab "From beginning" does, with the
/// detail page's words and icon. No confirm step (owner decision, 26 Nov).
private struct StarkfinStartOverButton: View {

    @Environment(MediaSession.self)
    private var mediaSession

    var body: some View {
        Button(L10n.playFromBeginning, systemImage: "gobackward") {
            guard mediaSession.seek(to: .zero) else { return }

            mediaSession.setPlaybackRequestStatus(status: .playing)
        }
    }
}

/// Upstream's Next Episode button, except that it plays the head of the PlayNext/PlayLast queue first,
/// like every other "next" (owner ruling, 2026-10-29).
private struct StarkfinNextButton: View {

    @Environment(MediaSession.self)
    private var mediaSession

    var body: some View {
        Button(L10n.playNextItem, systemImage: VideoPlayerActionButton.playNextItem.systemImage) {
            guard !mediaSession.starkfinAdvance(isAutomatic: false), let nextItem = mediaSession.queue?.nextItem else { return }

            mediaSession.playNewItem(intent: nextItem)
        }
    }
}

/// Reports whether Skip Intro / Skip Credits is on screen. The skip buttons depend on the playback position, so
/// this small view is the one that re-evaluates as the position moves, not the whole overlay.
private struct StarkfinOverlayActionsPresence: View {

    @Environment(VideoPlayer.ViewState.self)
    private var viewState

    @Binding
    var isPresenting: Bool

    var body: some View {
        Color.clear
            .onChange(of: viewState.isPresentingOverlayActions, initial: true) { _, newValue in
                isPresenting = newValue
            }
    }
}

/// What re-runs the PiP focus anchor: the controls hiding or showing, and subtitles turning on or off.
private struct PiPAnchorTrigger: Equatable {
    let isHidden: Bool
    let subtitlesOn: Bool
}

/// An invisible, focusable view that holds focus for a moment after the controls and skip buttons have gone, so tvOS
/// has a focused view to keep PiP clear of (NER-892). Without subtitles it is a dot in the middle of the screen; with
/// a subtitle track on it is a strip along the bottom covering the subtitle area (NER-1052). Presses still go to the player (skip, show
/// controls, play/pause), which handles them
/// above SwiftUI.
private struct StarkfinPiPFocusAnchor: View {

    /// How long the anchor stays after the controls hide (NER-916).
    static let lifetime: Duration = .seconds(2)

    /// Strip height with subtitles on: about two lines of subtitles, the height the owner found right for the
    /// earlier strip (`ca821e38`, 1080p points).
    private static let stripHeight: CGFloat = 118

    let coversSubtitles: Bool

    /// Nothing holds focus while the controls are hidden, so the anchor takes focus itself when it appears.
    @FocusState
    private var isFocused: Bool

    var body: some View {
        anchor
            .contentShape(Rectangle())
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .accessibilityHidden(true)
            .onAppear {
                isFocused = true
            }
    }

    /// The strip runs along the bottom of the progress bar's frame, where the earlier strip sat; the dot sits in the
    /// middle of the screen. The overlay's alignment places them: a frame here that fills the screen would make the
    /// focused view the whole screen, and tvOS can't keep PiP clear of that (NER-1052).
    @ViewBuilder
    private var anchor: some View {
        if coversSubtitles {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: Self.stripHeight)
        } else {
            Color.clear
                .frame(width: 8, height: 8)
        }
    }
}
