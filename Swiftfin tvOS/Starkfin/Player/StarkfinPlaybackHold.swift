//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import FactoryKit
import Foundation

extension Notifications.Key {

    /// Playback is over and its stop report has settled (`StarkfinPlaybackHold`), so held refreshes can run.
    static var starkfinPlaybackDidEnd: Key<Void> {
        Key("starkfinPlaybackDidEnd")
    }
}

/// Holds automatic refreshes while something is playing. Progress reports change the playing item's
/// user data every few seconds, which made Continue Watching, Next Up and series pages reload behind
/// the player (wasted requests and main-thread work on the A10X).
///
/// The hold lasts until the stop report has settled: the server answers it only after saving the
/// final position, and sends the user-data change it batched (`UserDataChanged`, 500 ms window) just
/// after. Refreshing at the moment the player stopped fetched the old position, and the server's
/// change then forced a second refresh (open bug 2). Held refreshes run once, when the hold ends.
@MainActor
enum StarkfinPlaybackHold {

    /// How long after the stop report is answered to wait for the server's batched user-data change.
    private static let stopReportGrace: Duration = .seconds(1)

    /// Set while a stop report is on its way or in its grace period. Compared by identity, so a stop
    /// report that overlaps the next item's does not end the hold early.
    private static var settlingStopReport: UUID?

    /// Whether to hold a refresh now. While held, `resume` runs once, when playback ends; `observation`
    /// keeps that wait alive and is reused if more refreshes are held meanwhile.
    static func hold(
        _ observation: inout AnyCancellable?,
        resume: @escaping @MainActor () -> Void
    ) -> Bool {
        guard Container.shared.mediaPlayerManager().hasActivePlayback || settlingStopReport != nil else { return false }

        if observation == nil {
            observation = Notifications[.starkfinPlaybackDidEnd]
                .publisher
                .first()
                .sink { _ in
                    MainActor.assumeIsolated { resume() }
                }
        }
        return true
    }

    /// A stop report is about to be queued (`MediaProgressReporter.stop`). Returns the report's identity
    /// for `stopReportDidFinish`.
    static func stopReportWillStart() -> UUID {
        let id = UUID()
        settlingStopReport = id
        return id
    }

    /// The stop report was answered (or failed). After the grace period, held refreshes run unless the
    /// next item is already playing, in which case they stay held until that playback ends.
    static func stopReportDidFinish(_ id: UUID) {
        Task { @MainActor in
            try? await Task.sleep(for: stopReportGrace)

            guard settlingStopReport == id else { return }

            settlingStopReport = nil

            guard !Container.shared.mediaPlayerManager().hasActivePlayback else { return }

            Notifications[.starkfinPlaybackDidEnd].post()
        }
    }

    /// Playback ended without an item to report (a failed or cancelled start): nothing to settle.
    static func playbackDidEndWithoutReport() {
        guard settlingStopReport == nil, !Container.shared.mediaPlayerManager().hasActivePlayback else { return }

        Notifications[.starkfinPlaybackDidEnd].post()
    }
}
