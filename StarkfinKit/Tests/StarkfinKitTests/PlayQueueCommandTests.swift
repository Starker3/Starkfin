//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

@MainActor
struct SerialTaskQueueTests {

    @Test
    func `commands run in the order they arrived, however long each takes`() async {
        // Review S3: a series (two lookups) then a single movie (none) must not swap places.
        let commands = SerialTaskQueue()
        var order: [String] = []

        commands.enqueue {
            try? await Task.sleep(for: .milliseconds(50))
            order.append("Peppa series")
        }
        commands.enqueue {
            order.append("Cars")
        }
        await commands.waitUntilIdle()

        #expect(order == ["Peppa series", "Cars"])
    }

    @Test
    func `a command doesn't start until the one before it has finished`() async {
        let commands = SerialTaskQueue()
        var running = 0
        var overlapped = false

        for _ in 0 ..< 3 {
            commands.enqueue {
                running += 1
                overlapped = overlapped || running > 1
                try? await Task.sleep(for: .milliseconds(10))
                running -= 1
            }
        }
        await commands.waitUntilIdle()

        #expect(!overlapped)
    }
}

struct PlayQueueCommandTests {

    private func decide(
        arrivedWhilePlaying: Bool,
        thatSessionStillPlaying: Bool = false,
        somethingPlayingNow: Bool,
        clearedSinceArrival: Bool = false
    ) -> PlayQueueCommand.Action {
        PlayQueueCommand.action(
            arrivedWhilePlaying: arrivedWhilePlaying,
            thatSessionStillPlaying: thatSessionStillPlaying,
            somethingPlayingNow: somethingPlayingNow,
            clearedSinceArrival: clearedSinceArrival
        )
    }

    @Test
    func `during playback the items are queued`() {
        #expect(decide(arrivedWhilePlaying: true, thatSessionStillPlaying: true, somethingPlayingNow: true) == .queue)
    }

    @Test
    func `with nothing playing the first item plays`() {
        #expect(decide(arrivedWhilePlaying: false, somethingPlayingNow: false) == .playNow)
    }

    @Test
    func `playback that stopped during the lookup drops the command`() {
        // Review S2: Back or Stop while "PlayNext Bluey" is being looked up; nothing may open.
        #expect(decide(arrivedWhilePlaying: true, thatSessionStillPlaying: false, somethingPlayingNow: false) == .drop)
    }

    @Test
    func `playback replaced during the lookup drops the command`() {
        // A PlayNow replaced what was playing: the queue belonged to the old playback.
        #expect(decide(arrivedWhilePlaying: true, thatSessionStillPlaying: false, somethingPlayingNow: true) == .drop)
    }

    @Test
    func `a Stop during the lookup drops the command`() {
        #expect(decide(arrivedWhilePlaying: false, somethingPlayingNow: false, clearedSinceArrival: true) == .drop)
        #expect(decide(
            arrivedWhilePlaying: true,
            thatSessionStillPlaying: true,
            somethingPlayingNow: true,
            clearedSinceArrival: true
        ) == .drop)
    }

    @Test
    func `a command that waited behind one that started playback is queued after it`() {
        // Review S3, scenario B: PlayNext Bambi then PlayNext Cars from Home. Cars joins Bambi's queue.
        #expect(decide(arrivedWhilePlaying: false, somethingPlayingNow: true) == .queue)
    }
}
