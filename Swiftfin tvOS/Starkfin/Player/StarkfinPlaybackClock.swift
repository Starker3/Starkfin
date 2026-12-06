//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import Foundation
import Observation

/// The playback position for the overlay, sampled at most every
/// `PlayerChrome.progressRefreshInterval` seconds (A10X).
///
/// Views that read `MediaSession.seconds` redraw on every player time update. This samples it from
/// the session's playback events instead, so the progress bar and its labels redraw at most twice
/// a second, and not at all while the position doesn't change (paused).
@MainActor
@Observable
final class StarkfinPlaybackClock {

    private(set) var seconds: Duration = .zero

    @ObservationIgnored
    private weak var mediaSession: MediaSession?
    @ObservationIgnored
    private var events: AnyCancellable?

    func attach(to mediaSession: MediaSession) {
        guard self.mediaSession !== mediaSession || events == nil else { return }

        self.mediaSession = mediaSession
        sample()

        events = mediaSession.playbackEvents
            .throttle(
                for: .seconds(PlayerChrome.progressRefreshInterval),
                scheduler: DispatchQueue.main,
                latest: true
            )
            .sink { [weak self] _ in
                self?.sample()
            }
    }

    func detach() {
        events = nil
        mediaSession = nil
    }

    /// Reads the position now, e.g. right after a scrub is committed.
    func sample() {
        guard let mediaSession else { return }

        let current = mediaSession.seconds

        if current != seconds {
            seconds = current
        }
    }
}
