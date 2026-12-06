//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What a PlayNext/PlayLast does once its items have been looked up. The lookup can take a while (a
/// series costs two requests), and the decision must follow what happened meanwhile (review S2).
public enum PlayQueueCommand {

    public enum Action: Equatable, Sendable {

        /// Add the items to the queue of what's playing.
        case queue
        /// Nothing is playing: play the first item, queue the rest.
        case playNow
        /// Playback was stopped, closed or replaced since the command arrived: do nothing.
        case drop
    }

    /// - Parameters:
    ///   - arrivedWhilePlaying: something was playing when the command arrived.
    ///   - thatSessionStillPlaying: that same playback is still going.
    ///   - somethingPlayingNow: anything is playing now, perhaps started by an earlier command.
    ///   - clearedSinceArrival: the queue was cleared since (Stop, the player closed, a profile switch).
    public static func action(
        arrivedWhilePlaying: Bool,
        thatSessionStillPlaying: Bool,
        somethingPlayingNow: Bool,
        clearedSinceArrival: Bool
    ) -> Action {
        if clearedSinceArrival {
            return .drop
        }

        if arrivedWhilePlaying {
            return thatSessionStillPlaying ? .queue : .drop
        }

        // Whatever started playing during the lookup, an earlier command or something chosen by hand, gets
        // the items queued behind it rather than replaced: unlike PlayNow, PlayNext never interrupts what's
        // playing (review N-E).
        return somethingPlayingNow ? .queue : .playNow
    }
}

/// Runs async jobs one at a time, in the order they were added (review S3): queue commands that need
/// lookups mustn't be overtaken by ones that don't.
@MainActor
public final class SerialTaskQueue {

    private var last: Task<Void, Never>?

    public init() {}

    public func enqueue(_ job: @escaping @MainActor () async -> Void) {
        let previous = last

        last = Task { @MainActor in
            await previous?.value
            await job()
        }
    }

    public func waitUntilIdle() async {
        await last?.value
    }
}
