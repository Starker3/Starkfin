//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import QuartzCore

/// Hold to scrub (NER-1044): holding left or right runs the progress bar back or forward, faster the longer it
/// is held, and letting go seeks there once. It replaces upstream's 2x speed boost on a held right press.
///
/// It drives upstream's own scrub (`ViewState.beginScrub`, `scrubbedSeconds`, `commitScrub`), the one pause and
/// swipe uses, so the bar, the knob, the trickplay preview and Back / Play/Pause / click handling are all
/// upstream's. The video keeps playing while held. A timer runs only while a press is held, four times a
/// second, and each tick only moves the bar (A10X). The speed curve and the click or hold decision are
/// `HoldScrub` in StarkfinKit.
@MainActor
final class StarkfinHoldScrub {

    private var timer: Timer?
    private var pressStart: CFTimeInterval = 0
    private var direction: HoldScrubDirection = .backward
    /// This press opened the scrub, so letting go lands it (or does nothing if something else ended it).
    private var startedScrub = false

    private weak var viewState: VideoPlayer.ViewState?
    private weak var mediaSession: MediaSession?

    /// A left or right press went down.
    func begin(_ direction: HoldScrubDirection, viewState: VideoPlayer.ViewState, mediaSession: MediaSession) {
        stopTimer()

        self.direction = direction
        self.viewState = viewState
        self.mediaSession = mediaSession
        pressStart = CACurrentMediaTime()

        // The first tick is the hold threshold itself, so a press is a hold exactly when a tick has run. A press
        // let go before it is a click; there is no stretch where a press is long enough to be a hold but still
        // ends as a click.
        let timer = Timer(
            fire: Date(timeIntervalSinceNow: HoldScrub.holdThreshold),
            interval: HoldScrub.tickInterval,
            repeats: true
        ) { [weak self] _ in
            // Added to the main run loop below.
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The press came up. `.jump` means it was a click (or a hold with no bar to run): the caller jumps as before.
    @discardableResult
    func end() -> HoldScrubRelease {
        stopTimer()

        let release = HoldScrub.release(startedScrub: startedScrub, isScrubbing: viewState?.isScrubbing == true)
        startedScrub = false

        if release == .commit, let viewState {
            // One seek, keeping playing or paused as it was.
            viewState.commitScrub()
            // The next click's toast counts from one jump again.
            viewState.jumpProgressObserver.reset()
        }

        return release
    }

    /// The press was cancelled, focus left the bar, the item changed or the player went away.
    func cancel() {
        stopTimer()

        if startedScrub, let viewState, viewState.isScrubbing {
            viewState.cancelScrub()
        }

        startedScrub = false
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let viewState, let mediaSession else {
            stopTimer()
            return
        }

        // A tick only runs once the press is a hold; the timer's tolerance must not turn the first one into a click.
        let heldFor = max(CACurrentMediaTime() - pressStart, HoldScrub.holdThreshold)

        let runtime = mediaSession.item.runtime?.seconds

        if !startedScrub {
            // No known length, or a swipe scrub is already open: letting go jumps, as before.
            guard HoldScrub.canScrub(runtime: runtime), mediaSession.canSeek, !viewState.isScrubbing else {
                stopTimer()
                return
            }

            viewState.beginScrub()

            guard viewState.isScrubbing else {
                stopTimer()
                return
            }

            startedScrub = true
        }

        // Back, Play/Pause or a click ended the scrub while held: stop moving the bar.
        guard viewState.isScrubbing, let runtime else {
            stopTimer()
            return
        }

        let next = HoldScrub.nextPosition(
            from: viewState.scrubbedSeconds.seconds,
            direction: direction,
            heldFor: heldFor,
            runtime: runtime
        )

        viewState.scrubbedSeconds = .seconds(next)
    }
}
