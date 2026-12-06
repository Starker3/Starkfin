//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct HoldScrubTests {

    private let film: Double = 7200
    private let episode: Double = 1320

    // MARK: Click or hold

    @Test
    func `a press shorter than half a second is a click`() {
        #expect(!HoldScrub.isHold(heldFor: 0))
        #expect(!HoldScrub.isHold(heldFor: 0.49))
        #expect(HoldScrub.isHold(heldFor: 0.5))
        #expect(HoldScrub.isHold(heldFor: 12))
    }

    @Test
    func `the timer ticks faster than the hold threshold`() {
        #expect(HoldScrub.tickInterval < HoldScrub.holdThreshold)
        #expect(HoldScrub.tickInterval >= 0.2)
    }

    // MARK: Speed

    @Test
    func `nothing moves before the press becomes a hold`() {
        #expect(HoldScrub.step(heldFor: 0.3, runtime: film) == 0)
    }

    @Test
    func `the bar starts with small steps`() {
        #expect(HoldScrub.step(heldFor: 0.5, runtime: film) == 10)
        #expect(HoldScrub.step(heldFor: 1.4, runtime: film) == 10)
    }

    @Test
    func `the bar speeds up the longer it is held`() {
        #expect(HoldScrub.step(heldFor: 1.5, runtime: film) == 30)
        #expect(HoldScrub.step(heldFor: 3.4, runtime: film) == 30)
        // After 3.5 s, 2% of a two-hour film per step.
        #expect(HoldScrub.step(heldFor: 3.5, runtime: film) == 144)
        #expect(HoldScrub.step(heldFor: 60, runtime: film) == 144)
    }

    @Test
    func `steps never shrink as the hold goes on, even for a short episode`() {
        var previous = 0.0
        for tick in 0 ... 40 {
            let step = HoldScrub.step(heldFor: Double(tick) * HoldScrub.tickInterval, runtime: episode)
            #expect(step >= previous)
            previous = step
        }
        // 2% of 22 minutes is under 30 s, so the fastest step stays at 30 s.
        #expect(HoldScrub.step(heldFor: 10, runtime: episode) == 30)
    }

    @Test
    func `going back 40 minutes in a film takes under 8 seconds of holding`() {
        var position = 4000.0
        var heldFor = 0.0
        while position > 1600, heldFor < 30 {
            heldFor += HoldScrub.tickInterval
            position = HoldScrub.nextPosition(from: position, direction: .backward, heldFor: heldFor, runtime: film)
        }
        #expect(position <= 1600)
        #expect(heldFor < 8)
    }

    // MARK: Moving and clamping

    @Test
    func `backward and forward move the same distance`() {
        #expect(HoldScrub.nextPosition(from: 600, direction: .backward, heldFor: 1, runtime: film) == 590)
        #expect(HoldScrub.nextPosition(from: 600, direction: .forward, heldFor: 1, runtime: film) == 610)
    }

    @Test
    func `holding past the start stops at the start`() {
        #expect(HoldScrub.nextPosition(from: 4, direction: .backward, heldFor: 1, runtime: film) == 0)
        #expect(HoldScrub.nextPosition(from: 0, direction: .backward, heldFor: 20, runtime: film) == 0)
    }

    @Test
    func `holding forward stops ten seconds before the end`() {
        #expect(HoldScrub.endMargin == 10)
        #expect(HoldScrub.nextPosition(from: 7185, direction: .forward, heldFor: 1, runtime: film) == 7190)
        #expect(HoldScrub.nextPosition(from: 7100, direction: .forward, heldFor: 60, runtime: film) == 7190)
        #expect(HoldScrub.nextPosition(from: 7190, direction: .forward, heldFor: 60, runtime: film) == 7190)
    }

    @Test
    func `holding forward inside the last ten seconds stays put`() {
        #expect(HoldScrub.nextPosition(from: 7195, direction: .forward, heldFor: 1, runtime: film) == 7195)
        #expect(HoldScrub.nextPosition(from: film, direction: .forward, heldFor: 20, runtime: film) == film)
    }

    @Test
    func `a title shorter than ten seconds doesn't move forward`() {
        #expect(HoldScrub.nextPosition(from: 2, direction: .forward, heldFor: 1, runtime: 8) == 2)
    }

    @Test
    func `holding backward from the last ten seconds still moves`() {
        #expect(HoldScrub.nextPosition(from: 7195, direction: .backward, heldFor: 1, runtime: film) == 7185)
    }

    @Test
    func `a position outside the title is brought back inside`() {
        #expect(HoldScrub.nextPosition(from: -50, direction: .forward, heldFor: 0.2, runtime: film) == 0)
        #expect(HoldScrub.nextPosition(from: 9000, direction: .backward, heldFor: 0.2, runtime: film) == film)
    }

    // MARK: Titles the bar can't run on

    @Test
    func `only a title with a known length can be scrubbed by holding`() {
        #expect(HoldScrub.canScrub(runtime: film))
        #expect(!HoldScrub.canScrub(runtime: nil))
        #expect(!HoldScrub.canScrub(runtime: 0))
        #expect(!HoldScrub.canScrub(runtime: -1))
        #expect(!HoldScrub.canScrub(runtime: .infinity))
        #expect(!HoldScrub.canScrub(runtime: .nan))
    }

    // MARK: Letting go

    @Test
    func `letting go of a click jumps as before`() {
        #expect(HoldScrub.release(startedScrub: false, isScrubbing: false) == .jump)
    }

    @Test
    func `letting go of a hold lands where the bar is`() {
        #expect(HoldScrub.release(startedScrub: true, isScrubbing: true) == .commit)
    }

    @Test
    func `letting go after Back, Play or a click ended the scrub does nothing`() {
        #expect(HoldScrub.release(startedScrub: true, isScrubbing: false) == .nothing)
    }

    @Test
    func `a hold that didn't start a scrub still jumps, as today`() {
        // No known length, or a swipe scrub was already open: today's click behaviour.
        #expect(HoldScrub.release(startedScrub: false, isScrubbing: true) == .jump)
    }
}
