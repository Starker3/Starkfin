//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PlaybackTimeFormatterTests {

    @Test
    func `minutes and seconds under an hour`() {
        #expect(PlaybackTimeFormatter.clock(0) == "0:00")
        #expect(PlaybackTimeFormatter.clock(5) == "0:05")
        #expect(PlaybackTimeFormatter.clock(245) == "4:05")
        #expect(PlaybackTimeFormatter.clock(3599) == "59:59")
    }

    @Test
    func `hours from an hour`() {
        #expect(PlaybackTimeFormatter.clock(3600) == "1:00:00")
        #expect(PlaybackTimeFormatter.clock(3723) == "1:02:03")
        #expect(PlaybackTimeFormatter.clock(36000) == "10:00:00")
    }

    @Test
    func `fractions round down and bad values show zero`() {
        #expect(PlaybackTimeFormatter.elapsed(position: 10.9) == "0:10")
        #expect(PlaybackTimeFormatter.elapsed(position: -3) == "0:00")
        #expect(PlaybackTimeFormatter.elapsed(position: .nan) == "0:00")
        #expect(PlaybackTimeFormatter.elapsed(position: .infinity) == "0:00")
    }

    @Test
    func `time left counts down from the runtime`() {
        // 45m episode, 13m 58.4s in: 31m 2s left.
        #expect(PlaybackTimeFormatter.remaining(position: 838.4, runtime: 2700) == "-31:02")
        // 2h movie at the start.
        #expect(PlaybackTimeFormatter.remaining(position: 0, runtime: 7200) == "-2:00:00")
    }

    @Test
    func `elapsed and time left add up to the runtime`() {
        let position = 10.4
        let runtime = 100.0
        #expect(PlaybackTimeFormatter.elapsed(position: position) == "0:10")
        #expect(PlaybackTimeFormatter.remaining(position: position, runtime: runtime) == "-1:30")
    }

    @Test
    func `no time left without a runtime, and never below zero`() {
        #expect(PlaybackTimeFormatter.remaining(position: 10, runtime: nil) == nil)
        #expect(PlaybackTimeFormatter.remaining(position: 10, runtime: 0) == nil)
        #expect(PlaybackTimeFormatter.remaining(position: 10, runtime: .nan) == nil)
        #expect(PlaybackTimeFormatter.remaining(position: 120, runtime: 100) == "-0:00")
    }
}
