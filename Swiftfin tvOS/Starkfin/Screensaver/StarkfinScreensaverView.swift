//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Observation
import SwiftUI

/// A caption under the photo: the title, then a faded second line, and an optional progress bar.
struct StarkfinScreensaverCaption: Equatable {

    var title: String
    var detail: String?
    /// 0...1, for Continue watching.
    var progress: Double?
}

/// One screensaver run (NER-933): the fallback chain, the settings read when it started, and what the
/// overlay shows. Mode views change it only through their `StarkfinScreensaverModeContext`.
@MainActor
@Observable
final class StarkfinScreensaverModel {

    struct CaptionRequest: Equatable {

        let caption: StarkfinScreensaverCaption?
        let corner: ScreensaverCorner
    }

    let chain: [ScreensaverMode]
    let showClock: Bool
    let showCaptions: Bool
    let interval: TimeInterval
    let loop: ScreensaverLoop
    let isOverPausedPlayer: Bool
    private let motion: [ScreensaverMode: Bool]

    private(set) var index = 0
    /// The corner clock, or nil when the mode has none (Clock only draws its own).
    private(set) var clockCorner: ScreensaverCorner?
    private(set) var captionRequest: CaptionRequest?
    /// Landscapes: the soft shade in the clock's corner.
    private(set) var showsCornerShade = false
    /// Hand over after has passed: the keep-awake clip stopped, and Aerials is due after the Apple TV's own delay.
    var isHandedOver = false
    /// Aerials hasn't taken over well after hand-over (`ScreensaverRules.darkAfterTurnOff`): fade to black.
    var isTurnedOff = false

    private var defaultCaptionCorner: ScreensaverCorner?

    var current: ScreensaverMode? {
        chain.indices.contains(index) ? chain[index] : nil
    }

    init(
        chain: [ScreensaverMode],
        showClock: Bool,
        showCaptions: Bool,
        interval: TimeInterval,
        loop: ScreensaverLoop,
        motion: [ScreensaverMode: Bool],
        isOverPausedPlayer: Bool
    ) {
        self.chain = chain
        self.showClock = showClock
        self.showCaptions = showCaptions
        self.interval = interval
        self.loop = loop
        self.motion = motion
        self.isOverPausedPlayer = isOverPausedPlayer
        applyPlacement()
    }

    func motion(for mode: ScreensaverMode) -> Bool {
        motion[mode] ?? ScreensaverRules.defaultMotion(for: mode)
    }

    fileprivate func fail(_ mode: ScreensaverMode) {
        guard mode == current else { return }

        index += 1
        applyPlacement()
    }

    fileprivate func setCaption(_ caption: StarkfinScreensaverCaption?, from mode: ScreensaverMode) {
        guard mode == current, let corner = defaultCaptionCorner else { return }

        captionRequest = CaptionRequest(caption: showCaptions ? caption : nil, corner: corner)
    }

    fileprivate func showPhoto(
        clock: ScreensaverCorner?,
        caption corner: ScreensaverCorner?,
        text: StarkfinScreensaverCaption?,
        from mode: ScreensaverMode
    ) {
        guard mode == current else { return }

        let placement = ScreensaverRules.placement(for: mode, photoClock: clock, photoCaption: corner)
        if case let .corner(clockCorner) = placement.clock {
            self.clockCorner = clockCorner
        }
        showsCornerShade = true
        if let captionCorner = placement.caption {
            captionRequest = CaptionRequest(caption: showCaptions ? text : nil, corner: captionCorner)
        }
    }

    private func applyPlacement() {
        captionRequest = nil
        showsCornerShade = false
        guard let current else {
            clockCorner = nil
            defaultCaptionCorner = nil
            return
        }

        let placement = ScreensaverRules.placement(for: current)
        if case let .corner(corner) = placement.clock {
            clockCorner = corner
        } else {
            clockCorner = nil
        }
        defaultCaptionCorner = placement.caption
    }
}

/// What a mode view gets (NER-933). Calls from a mode that is no longer current are ignored, so a
/// late load from a failed mode can't touch the overlay.
@MainActor
struct StarkfinScreensaverModeContext {

    let mode: ScreensaverMode
    fileprivate let model: StarkfinScreensaverModel

    /// The Motion setting for this mode.
    var motion: Bool {
        model.motion(for: mode)
    }

    /// Change photo every, in seconds.
    var interval: TimeInterval {
        model.interval
    }

    /// Play the animation (Starkfin logo).
    var loop: ScreensaverLoop {
        model.loop
    }

    /// A player session is open and paused underneath (Starkfin logo holds its still).
    var isOverPausedPlayer: Bool {
        model.isOverPausedPlayer
    }

    /// Hand over after has passed. Starkfin logo stops playing its video: any video playing would keep restarting
    /// tvOS's own delay, so Aerials would never take over.
    var isHandedOver: Bool {
        model.isHandedOver
    }

    /// The Captions setting, for a mode's caption scrim. The caption itself is hidden by the overlay.
    var showCaptions: Bool {
        model.showCaptions
    }

    /// Nothing to show, or it failed: the screensaver moves on to the next mode in the fallback chain.
    func fail() {
        model.fail(mode)
    }

    /// Library items and Continue watching: the caption in the mode's corner. Nil hides it. Ignored when
    /// Captions is off. The overlay swaps it only after the old caption has faded out.
    func setCaption(_ caption: StarkfinScreensaverCaption?) {
        model.setCaption(caption, from: mode)
    }

    /// Landscapes, when a photo starts to show: moves the clock and its corner shade to the photo's
    /// clock corner now, and the caption to the photo's caption corner once the old caption has faded.
    func showPhoto(clock: ScreensaverCorner?, caption: ScreensaverCorner?, text: StarkfinScreensaverCaption?) {
        model.showPhoto(clock: clock, caption: caption, text: text, from: mode)
    }
}

/// The screensaver's root view (NER-933): the current mode, the overlay and the fade to black.
struct StarkfinScreensaverView: View {

    private static let turnOffFade: TimeInterval = 2

    let model: StarkfinScreensaverModel
    let onExit: () -> Void

    /// Set once the fade to black has finished, which removes the mode and overlay so they stop working.
    @State
    private var isDark = false

    var body: some View {
        ZStack {
            Color.black

            if !isDark {
                if let mode = model.current {
                    modeView(for: mode)
                        .id(mode)
                }

                StarkfinScreensaverOverlay(model: model)
            }

            Color.black
                .opacity(model.isTurnedOff ? 1 : 0)
                .animation(.easeInOut(duration: Self.turnOffFade), value: model.isTurnedOff)
        }
        .ignoresSafeArea()
        .focusable()
        .focusEffectDisabled()
        // Menu closes the screensaver and goes no further: no page pops and the app doesn't exit.
        .onExitCommand(perform: onExit)
        .task(id: model.isTurnedOff) {
            guard model.isTurnedOff else { return }

            try? await Task.sleep(for: .seconds(Self.turnOffFade))
            guard !Task.isCancelled else { return }

            isDark = true
        }
    }

    /// The mode hook: each mode view takes a context, calls `context.fail()` when it has nothing to show,
    /// and reports its caption (and, for Landscapes, the photo's corners) through the context.
    @ViewBuilder
    private func modeView(for mode: ScreensaverMode) -> some View {
        let context = StarkfinScreensaverModeContext(mode: mode, model: model)
        switch mode {
        case .landscapes:
            StarkfinLandscapesView(context: context)
        case .clock:
            StarkfinClockOnlyView(context: context)
        case .library:
            StarkfinLibraryItemsView(context: context)
        case .continueWatching:
            StarkfinContinueWatchingView(context: context)
        case .logo:
            StarkfinLogoView(context: context)
        // Off never reaches the chain.
        case .off:
            StarkfinScreensaverUnavailableMode(context: context)
        }
    }
}

/// A mode with nothing to show: it fails at once, so the chain falls through to the next mode.
private struct StarkfinScreensaverUnavailableMode: View {

    let context: StarkfinScreensaverModeContext

    var body: some View {
        Color.clear
            .onAppear {
                context.fail()
            }
    }
}
