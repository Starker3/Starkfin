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

struct PinLockoutTests {

    /// 2026-10-28 21:00:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_221_200)

    private func secondsAgo(_ seconds: TimeInterval) -> Date {
        now.addingTimeInterval(-seconds)
    }

    /// `count` wrong PINs in a row, the last one `secondsAgo` before `now`.
    private func misses(_ count: Int, secondsAgo seconds: TimeInterval = 0) -> PinAttempts {
        var attempts = PinAttempts()
        for _ in 0 ..< count {
            attempts = PinLockout.recordingFailure(attempts, now: secondsAgo(seconds))
        }
        return attempts
    }

    // MARK: - Counting

    @Test
    func `starts with no failures`() {
        let attempts = PinAttempts()

        #expect(attempts.failures == 0)
        #expect(attempts.lastFailure == nil)
        #expect(PinLockout.remainingWait(attempts, now: now) == nil)
    }

    @Test
    func `each wrong PIN counts and is stamped`() {
        let once = PinLockout.recordingFailure(PinAttempts(), now: secondsAgo(10), newRunID: "r", newMissID: "m")
        let twice = PinLockout.recordingFailure(once, now: now, newMissID: "m2")

        #expect(once == PinAttempts(failures: 1, lastFailure: secondsAgo(10), runID: "r", lastMissID: "m"))
        #expect(twice == PinAttempts(failures: 2, lastFailure: now, runID: "r", lastMissID: "m2"))
    }

    @Test
    func `a negative count is read as none`() {
        #expect(PinAttempts(failures: -3).failures == 0)
    }

    @Test
    func `the count never overflows`() {
        let attempts = PinLockout.recordingFailure(PinAttempts(failures: Int.max, lastFailure: now), now: now)

        #expect(attempts.failures == Int.max)
    }

    // MARK: - Waits

    @Test
    func `four wrong PINs in a row never wait`() {
        for count in 0 ... 4 {
            #expect(PinLockout.wait(afterFailures: count) == nil, "\(count)")
            #expect(PinLockout.remainingWait(misses(count), now: now) == nil, "\(count)")
        }
    }

    @Test
    func `the wait grows from the fifth wrong PIN, then stays at ten minutes`() {
        #expect(PinLockout.freeAttempts == 5)
        #expect(PinLockout.wait(afterFailures: 5) == 30)
        #expect(PinLockout.wait(afterFailures: 6) == 120)
        #expect(PinLockout.wait(afterFailures: 7) == 600)
        #expect(PinLockout.wait(afterFailures: 8) == 600)
        #expect(PinLockout.wait(afterFailures: 1000) == 600)
    }

    @Test
    func `the wait counts down from the last wrong PIN`() {
        #expect(PinLockout.remainingWait(misses(5), now: now) == 30)
        #expect(PinLockout.remainingWait(misses(5, secondsAgo: 10), now: now) == 20)
        #expect(PinLockout.remainingWait(misses(6, secondsAgo: 60), now: now) == 60)
        #expect(PinLockout.remainingWait(misses(7, secondsAgo: 599), now: now) == 1)
    }

    @Test
    func `a PIN may be tried once the wait is over`() {
        #expect(PinLockout.remainingWait(misses(5, secondsAgo: 30), now: now) == nil)
        #expect(PinLockout.remainingWait(misses(6, secondsAgo: 121), now: now) == nil)
        #expect(PinLockout.remainingWait(misses(9, secondsAgo: 3600), now: now) == nil)
    }

    @Test
    func `a miss after a wait starts a longer one`() {
        let afterFirstWait = misses(5, secondsAgo: 31)
        #expect(PinLockout.remainingWait(afterFirstWait, now: now) == nil)

        let sixth = PinLockout.recordingFailure(afterFirstWait, now: now)
        #expect(PinLockout.remainingWait(sixth, now: now) == 120)
    }

    @Test
    func `a right PIN starts again from zero`() {
        // The app stores `PinAttempts()` after a right PIN.
        let reset = PinAttempts()
        let next = PinLockout.recordingFailure(reset, now: now)

        #expect(PinLockout.remainingWait(next, now: now) == nil)
        #expect(next.failures == 1)
    }

    // MARK: - Clock

    @Test
    func `a stamp in the future counts as no time passed`() {
        let ahead = PinAttempts(failures: 5, lastFailure: now.addingTimeInterval(3600))

        #expect(PinLockout.remainingWait(ahead, now: now) == 30)
    }

    @Test
    func `normalizing moves a future stamp to now, so the wait ends`() {
        let ahead = PinAttempts(failures: 6, lastFailure: now.addingTimeInterval(86400))
        let normalized = PinLockout.normalized(ahead, now: now)

        #expect(normalized == PinAttempts(failures: 6, lastFailure: now))
        #expect(PinLockout.remainingWait(normalized, now: now.addingTimeInterval(121)) == nil)
    }

    @Test
    func `normalizing stamps a miss that has no time`() {
        let unstamped = PinAttempts(failures: 5, lastFailure: nil)

        #expect(PinLockout.normalized(unstamped, now: now) == PinAttempts(failures: 5, lastFailure: now))
    }

    @Test
    func `normalizing leaves good and empty attempts alone`() {
        let good = misses(5, secondsAgo: 10)

        #expect(PinLockout.normalized(good, now: now) == good)
        #expect(PinLockout.normalized(PinAttempts(), now: now) == PinAttempts())
    }

    // MARK: - Moving the clock forward (NER-821)

    @Test
    func `a wrong PIN is stamped with the time since the TV started`() {
        let attempts = PinLockout.recordingFailure(PinAttempts(), now: now, monotonic: 5000, newRunID: "r", newMissID: "m")

        #expect(attempts == PinAttempts(failures: 1, lastFailure: now, lastFailureMonotonic: 5000, runID: "r", lastMissID: "m"))
    }

    @Test
    func `moving the clock forward doesn't shorten the wait`() {
        // Five misses at 5000 s since the TV started; the date then moved on an hour, but only 10 s passed.
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000)

        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(3600), monotonic: 5010) == 20)
    }

    @Test
    func `the wait ends when both clocks say it has`() {
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000)

        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(31), monotonic: 5031) == nil)
    }

    @Test
    func `after the TV restarts only the date and time count`() {
        // The time since start went back below the stamp: the TV restarted, so it says nothing.
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000)

        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(10), monotonic: 40) == 20)
        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(31), monotonic: 40) == nil)
    }

    @Test
    func `normalizing keeps the time since the TV started`() {
        let ahead = PinAttempts(
            failures: 5,
            lastFailure: now.addingTimeInterval(3600),
            lastFailureMonotonic: 5000,
            lastFailureBoot: "A"
        )

        #expect(PinLockout.normalized(ahead, now: now).lastFailureMonotonic == 5000)
        #expect(PinLockout.normalized(ahead, now: now).lastFailureBoot == "A")
    }

    // MARK: - Restarting the TV (NER-867 L2)

    @Test
    func `a wrong PIN is stamped with the TV's start`() {
        let attempts = PinLockout.recordingFailure(PinAttempts(), now: now, monotonic: 5000, boot: "A", newRunID: "r", newMissID: "m")

        #expect(attempts == PinAttempts(
            failures: 1,
            lastFailure: now,
            lastFailureMonotonic: 5000,
            lastFailureBoot: "A",
            runID: "r",
            lastMissID: "m"
        ))
    }

    @Test
    func `after a restart the wait doesn't come back once the TV has been up longer than at the miss`() {
        // Five misses two days after the TV started; it restarted that night, and two days and a bit
        // later the new time since start passed the stamp. Only 5 s apart by that clock, but days by the date.
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 172_800, lastFailureBoot: "A")
        let later = now.addingTimeInterval(4 * 86400)

        #expect(PinLockout.remainingWait(attempts, now: later, monotonic: 172_805, boot: "B") == nil)
        // Without a boot to compare, the old rule applies and the wait comes back.
        #expect(PinLockout.remainingWait(attempts, now: later, monotonic: 172_805) == 25)
    }

    @Test
    func `the same start still stops the clock being moved forward`() {
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000, lastFailureBoot: "A")

        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(3600), monotonic: 5010, boot: "A") == 20)
    }

    @Test
    func `after a restart only the date and time count, whatever the time since start`() {
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000, lastFailureBoot: "A")

        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(10), monotonic: 9000, boot: "B") == 20)
        #expect(PinLockout.remainingWait(attempts, now: now.addingTimeInterval(31), monotonic: 9000, boot: "B") == nil)
    }

    // MARK: - The count starting again (NER-797)

    private let fourHours: TimeInterval = 4 * 3600

    @Test
    func `within one start the count starts again once the re-ask time has passed`() {
        let attempts = PinAttempts(failures: 7, lastFailure: now, lastFailureMonotonic: 5000, lastFailureBoot: "A")

        let justBefore = PinLockout.decayed(attempts, monotonic: 5000 + fourHours - 1, boot: "A", resetAfter: fourHours)
        let after = PinLockout.decayed(attempts, monotonic: 5000 + fourHours, boot: "A", resetAfter: fourHours)

        #expect(justBefore == attempts)
        #expect(after == PinAttempts())
    }

    @Test
    func `moving the clock forward doesn't start the count again`() {
        // The date is ignored: only 60 s have passed since the miss on this start.
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000, lastFailureBoot: "A")

        #expect(PinLockout.decayed(attempts, monotonic: 5060, boot: "A", resetAfter: fourHours) == attempts)
    }

    @Test
    func `restarting and moving the date doesn't start the count again`() {
        // Restarted (boot B, 60 s up) and the date moved on days: the count stays, measured from now.
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000, lastFailureBoot: "A")

        let afterRestart = PinLockout.decayed(attempts, monotonic: 60, boot: "B", resetAfter: fourHours)

        #expect(afterRestart.failures == 5)
        #expect(afterRestart.resetFromMonotonic == 60)
        #expect(afterRestart.resetFromBoot == "B")
        // The miss's own stamp is kept, so the wait still goes by the miss (NER-867 L2).
        #expect(afterRestart.lastFailureMonotonic == 5000)
        #expect(afterRestart.lastFailureBoot == "A")
        #expect(PinLockout.remainingWait(afterRestart, now: now.addingTimeInterval(86400), monotonic: 60, boot: "B") == nil)
    }

    @Test
    func `after a restart the count starts again once the re-ask time has passed on the new start`() {
        let restarted = PinAttempts(
            failures: 5,
            lastFailure: now,
            lastFailureMonotonic: 5000,
            lastFailureBoot: "A",
            resetFromMonotonic: 60,
            resetFromBoot: "B"
        )

        #expect(PinLockout.decayed(restarted, monotonic: 60 + fourHours - 1, boot: "B", resetAfter: fourHours) == restarted)
        #expect(PinLockout.decayed(restarted, monotonic: 60 + fourHours, boot: "B", resetAfter: fourHours) == PinAttempts())
    }

    @Test
    func `without a boot id a restart shows as the time since start going back`() {
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000)

        let afterRestart = PinLockout.decayed(attempts, monotonic: 40, resetAfter: fourHours)

        #expect(afterRestart.failures == 5)
        #expect(afterRestart.resetFromMonotonic == 40)
    }

    @Test
    func `a new wrong PIN measures the reset time from itself again`() {
        let restarted = PinAttempts(
            failures: 5,
            lastFailure: now,
            lastFailureMonotonic: 5000,
            lastFailureBoot: "A",
            resetFromMonotonic: 60,
            resetFromBoot: "B"
        )

        let missed = PinLockout.recordingFailure(restarted, now: now, monotonic: 100, boot: "B")

        #expect(missed.resetFromMonotonic == nil)
        #expect(PinLockout.decayed(missed, monotonic: 100 + fourHours, boot: "B", resetAfter: fourHours) == PinAttempts())
    }

    @Test
    func `with the re-ask off the count never starts again by itself`() {
        let attempts = PinAttempts(failures: 5, lastFailure: now, lastFailureMonotonic: 5000, lastFailureBoot: "A")

        #expect(PinLockout.decayed(attempts, monotonic: 5000 + 30 * 86400, boot: "A", resetAfter: nil) == attempts)
    }

    @Test
    func `no misses or no time since start leaves the count alone`() {
        #expect(PinLockout.decayed(PinAttempts(), monotonic: 9000, resetAfter: 3600) == PinAttempts())

        let stamped = misses(3, secondsAgo: 30 * 86400)
        #expect(PinLockout.decayed(stamped, monotonic: nil, resetAfter: 3600) == stamped)
    }

    // MARK: - The Settings toggle

    @Test
    func `the toggle starts off`() {
        #expect(PinLockout.isOnByDefault == false)
    }

    @Test
    func `off, wrong PINs aren't counted`() {
        let none = PinLockout.recordingFailure(PinAttempts(), now: now, isOn: false)
        let some = misses(3, secondsAgo: 10)

        #expect(none == PinAttempts())
        #expect(PinLockout.recordingFailure(some, now: now, isOn: false) == some)
    }

    @Test
    func `off, nobody waits, even with misses counted while it was on`() {
        for count in [0, 4, 5, 6, 7, 100] {
            #expect(PinLockout.remainingWait(misses(count), now: now, isOn: false) == nil, "\(count)")
        }
    }

    @Test
    func `off, any number of wrong PINs never starts a wait`() {
        var attempts = PinAttempts()
        for _ in 0 ..< 20 {
            attempts = PinLockout.recordingFailure(attempts, now: now, isOn: false)
            #expect(PinLockout.remainingWait(attempts, now: now, isOn: false) == nil)
        }
        #expect(attempts == PinAttempts())
    }

    @Test
    func `on, the same rule as before`() {
        var attempts = PinAttempts()
        for count in 1 ... 7 {
            attempts = PinLockout.recordingFailure(attempts, now: now, isOn: true)
            #expect(attempts.failures == count)
            #expect(PinLockout.remainingWait(attempts, now: now, isOn: true) == PinLockout.remainingWait(attempts, now: now))
        }
        #expect(PinLockout.remainingWait(misses(4), now: now, isOn: true) == nil)
        #expect(PinLockout.remainingWait(misses(5), now: now, isOn: true) == 30)
        #expect(PinLockout.remainingWait(misses(6), now: now, isOn: true) == 120)
        #expect(PinLockout.remainingWait(misses(7), now: now, isOn: true) == 600)
    }

    @Test
    func `turned on from zero, the first wait comes at the fifth wrong PIN`() {
        // The app stores `PinAttempts()` for every profile when the toggle changes.
        var attempts = PinAttempts()
        for _ in 0 ..< 4 {
            attempts = PinLockout.recordingFailure(attempts, now: now, isOn: true)
        }

        #expect(attempts.failures == 4)
        #expect(PinLockout.remainingWait(attempts, now: now, isOn: true) == nil)

        attempts = PinLockout.recordingFailure(attempts, now: now, isOn: true)
        #expect(PinLockout.remainingWait(attempts, now: now, isOn: true) == 30)
    }

    // MARK: - Taking back a miss the server couldn't check (owner, 15 Nov)

    @Test
    func `taking back the only miss since restores the count exactly`() {
        let before = misses(2, secondsAgo: 300)
        let recorded = PinLockout.recordingFailure(before, now: now, monotonic: 900, boot: "A")

        #expect(PinLockout.takingBackFailure(current: recorded, recorded: recorded, before: before) == before)
    }

    @Test
    func `taking back the miss that started a wait cancels the wait`() {
        let before = misses(4, secondsAgo: 60)
        let recorded = PinLockout.recordingFailure(before, now: now)
        #expect(PinLockout.remainingWait(recorded, now: now) == 30)

        let restored = PinLockout.takingBackFailure(current: recorded, recorded: recorded, before: before)
        #expect(restored == before)
        #expect(PinLockout.remainingWait(restored, now: now) == nil)
    }

    @Test
    func `taking back from no misses gives no misses`() {
        let recorded = PinLockout.recordingFailure(PinAttempts(), now: now)

        #expect(PinLockout.takingBackFailure(current: recorded, recorded: recorded, before: PinAttempts()) == PinAttempts())
    }

    @Test
    func `a count cleared in between stays cleared`() {
        let before = misses(3)
        let recorded = PinLockout.recordingFailure(before, now: now)

        #expect(PinLockout.takingBackFailure(current: PinAttempts(), recorded: recorded, before: before) == PinAttempts())
    }

    @Test
    func `misses counted in between are kept and only this one is taken back`() {
        let before = misses(1, secondsAgo: 120)
        let recorded = PinLockout.recordingFailure(before, now: secondsAgo(10))
        let later = PinLockout.recordingFailure(recorded, now: now)

        let result = PinLockout.takingBackFailure(current: later, recorded: recorded, before: before)
        #expect(result.failures == 2)
        #expect(result.lastFailure == now)
    }

    @Test
    func `a reset time measured in between doesn't stop the miss being taken back`() {
        let before = misses(2, secondsAgo: 60)
        let recorded = PinLockout.recordingFailure(before, now: now, monotonic: 500, boot: "A")
        var decayed = recorded
        decayed.resetFromMonotonic = 20
        decayed.resetFromBoot = "B"

        #expect(PinLockout.takingBackFailure(current: decayed, recorded: recorded, before: before) == before)
    }

    @Test
    func `with the limit off nothing was counted, so nothing changes`() {
        let before = misses(2)
        let recorded = PinLockout.recordingFailure(before, now: now, isOn: false)

        #expect(PinLockout.takingBackFailure(current: recorded, recorded: recorded, before: before) == before)
    }

    // MARK: - Taking back, through the app's storage (fix round 1, C1, M1, M6)

    /// What the app stores and reads back: whole seconds.
    private func roundTrip(_ attempts: PinAttempts) -> PinAttempts {
        PinAttempts(stored: attempts.stored)
    }

    @Test
    func `stored attempts read back in whole seconds, with their run`() {
        let attempts = PinLockout.recordingFailure(
            PinAttempts(),
            now: now.addingTimeInterval(0.7),
            monotonic: 1234.56,
            boot: "A",
            newRunID: "run-1"
        )
        let read = roundTrip(attempts)

        #expect(read.failures == 1)
        #expect(read.lastFailure == now)
        #expect(read.lastFailureMonotonic == 1234)
        #expect(read.lastFailureBoot == "A")
        #expect(read.runID == "run-1")
        #expect(roundTrip(PinAttempts()) == PinAttempts())
    }

    @Test
    func `a miss stamped with fractions of a second is still taken back after storage`() {
        let before = roundTrip(misses(2, secondsAgo: 300))
        let recorded = PinLockout.recordingFailure(before, now: now.addingTimeInterval(0.4), monotonic: 900.9, boot: "A")
        let current = roundTrip(recorded)

        let restored = PinLockout.takingBackFailure(current: current, recorded: recorded, before: before)
        #expect(roundTrip(restored) == before)
    }

    @Test
    func `after storage, taking back the miss that started a wait cancels the wait`() {
        let before = roundTrip(misses(4, secondsAgo: 60))
        let recorded = PinLockout.recordingFailure(before, now: now.addingTimeInterval(0.3), monotonic: 77.7, boot: "A")
        let current = roundTrip(recorded)
        #expect(PinLockout.remainingWait(current, now: now, monotonic: 78, boot: "A") != nil)

        let restored = roundTrip(PinLockout.takingBackFailure(current: current, recorded: recorded, before: before))
        #expect(restored.failures == 4)
        #expect(PinLockout.remainingWait(restored, now: now, monotonic: 78, boot: "A") == nil)
    }

    @Test
    func `a miss counted after this one stays after storage`() {
        let before = roundTrip(misses(1, secondsAgo: 120))
        let recorded = PinLockout.recordingFailure(before, now: secondsAgo(9.5))
        let later = roundTrip(PinLockout.recordingFailure(roundTrip(recorded), now: now.addingTimeInterval(0.2)))

        let result = roundTrip(PinLockout.takingBackFailure(current: later, recorded: recorded, before: before))
        #expect(result.failures == 2)
        #expect(result.lastFailure == now)
    }

    @Test
    func `a count cleared and then grown again isn't touched`() {
        // M1: this submit's miss went with the clear; the misses now counted are someone else's.
        let recorded = PinLockout.recordingFailure(PinAttempts(), now: secondsAgo(20), newRunID: "ours")

        let grewByTwo = roundTrip(PinLockout.recordingFailure(
            PinLockout.recordingFailure(PinAttempts(), now: secondsAgo(5), newRunID: "theirs"),
            now: now
        ))
        #expect(PinLockout.takingBackFailure(current: grewByTwo, recorded: recorded, before: PinAttempts()) == grewByTwo)

        let grewByOne = roundTrip(PinLockout.recordingFailure(PinAttempts(), now: now, newRunID: "theirs"))
        #expect(PinLockout.takingBackFailure(current: grewByOne, recorded: recorded, before: PinAttempts()) == grewByOne)
    }

    @Test
    func `a run carries on through later misses and starts again after a clear`() {
        let first = PinLockout.recordingFailure(PinAttempts(), now: secondsAgo(10), newRunID: "one")
        let second = PinLockout.recordingFailure(first, now: now, newRunID: "two")
        #expect(second.runID == "one")

        let restarted = PinLockout.recordingFailure(PinAttempts(), now: now, newRunID: "three")
        #expect(restarted.runID == "three")

        // A count stored before runs were kept gets one at its next miss.
        let legacy = PinAttempts(failures: 2, lastFailure: secondsAgo(30))
        #expect(PinLockout.recordingFailure(legacy, now: now, newRunID: "four").runID == "four")
    }

    // MARK: - Text

    @Test
    func `wait text in seconds, then whole minutes rounded up`() {
        #expect(PinLockout.waitText(30) == "30 seconds")
        #expect(PinLockout.waitText(29.2) == "30 seconds")
        #expect(PinLockout.waitText(1) == "1 second")
        #expect(PinLockout.waitText(0.2) == "1 second")
        #expect(PinLockout.waitText(59) == "59 seconds")
        #expect(PinLockout.waitText(60) == "1 minute")
        #expect(PinLockout.waitText(61) == "2 minutes")
        #expect(PinLockout.waitText(120) == "2 minutes")
        #expect(PinLockout.waitText(600) == "10 minutes")
        #expect(PinLockout.waitText(599.5) == "10 minutes")
    }

    @Test
    func `wait text survives odd values`() {
        #expect(PinLockout.waitText(0) == "1 second")
        #expect(PinLockout.waitText(-5) == "1 second")
        #expect(PinLockout.waitText(.infinity) == "1 second")
        #expect(PinLockout.waitText(.nan) == "1 second")
    }

    @Test
    func `locked-out message names the profile and the wait`() {
        #expect(PinLockout.lockedOutMessage(username: "Sam", remaining: 120) == "Too many wrong PINs for Sam. Try again in 2 minutes.")
    }

    // MARK: - Taking back is per miss, through storage (port of the Samsung Task 9 review fix)

    /// The count as the app stores it, with the app's record and one-shot take-back.
    private final class Stored {
        var attempts: PinAttempts
        init(_ attempts: PinAttempts) {
            self.attempts = PinAttempts(stored: attempts.stored)
        }
    }

    private struct Miss {
        let before: PinAttempts
        let recorded: PinAttempts
        var takenBack = false
    }

    private func record(_ store: Stored, now at: Date, id: String) -> Miss {
        let before = store.attempts
        let updated = PinLockout.recordingFailure(before, now: at, monotonic: 100, boot: "A", newRunID: "run", newMissID: id)
        store.attempts = PinAttempts(stored: updated.stored)
        return Miss(before: before, recorded: PinAttempts(stored: updated.stored))
    }

    private func takeBack(_ store: Stored, _ miss: inout Miss) {
        guard !miss.takenBack else { return }

        miss.takenBack = true
        let back = PinLockout.takingBackFailure(current: store.attempts, recorded: miss.recorded, before: miss.before)
        store.attempts = PinAttempts(stored: back.stored)
    }

    @Test
    func `each recorded miss gets its own id`() {
        let one = PinLockout.recordingFailure(PinAttempts(), now: now)
        let two = PinLockout.recordingFailure(one, now: now)

        #expect(one.lastMissID != nil)
        #expect(two.lastMissID != one.lastMissID)
        #expect(roundTrip(two).lastMissID == two.lastMissID)
    }

    @Test
    func `a later miss keeps its wait when an earlier miss is taken back`() {
        // (a) Four misses, then the 5th (unchecked) and a real 6th at +20 s. Taking the 5th back mustn't
        // give the 6th the 5th's older stamp: its 2 minute wait runs from its own miss.
        let store = Stored(misses(4, secondsAgo: 100))
        var fifth = record(store, now: secondsAgo(30), id: "m5")
        _ = record(store, now: now, id: "m6")

        takeBack(store, &fifth)

        #expect(store.attempts.failures == 5)
        #expect(store.attempts.lastFailure == now)
        #expect(PinLockout.remainingWait(store.attempts, now: now, monotonic: 100, boot: "A") == 30)
    }

    @Test
    func `taking the same miss back twice removes only that miss`() {
        // (b)
        let store = Stored(misses(1, secondsAgo: 100))
        var miss = record(store, now: secondsAgo(10), id: "m2")
        _ = record(store, now: now, id: "m3")

        takeBack(store, &miss)
        takeBack(store, &miss)

        #expect(store.attempts.failures == 2)
        #expect(store.attempts.lastFailure == now)
    }

    @Test
    func `two unchecked misses taken back oldest first leave no count`() {
        // (c)
        let store = Stored(PinAttempts())
        var first = record(store, now: secondsAgo(10), id: "m1")
        var second = record(store, now: now, id: "m2")

        takeBack(store, &first)
        takeBack(store, &second)

        #expect(store.attempts == PinAttempts())
    }

    @Test
    func `two unchecked misses taken back newest first leave no count`() {
        let store = Stored(PinAttempts())
        var first = record(store, now: secondsAgo(10), id: "m1")
        var second = record(store, now: now, id: "m2")

        takeBack(store, &second)
        takeBack(store, &first)

        #expect(store.attempts == PinAttempts())
    }

    @Test
    func `a miss from a different run is left alone`() {
        let store = Stored(PinAttempts())
        var old = record(store, now: secondsAgo(10), id: "m1")
        store.attempts = PinAttempts()
        let theirs = PinLockout.recordingFailure(PinAttempts(), now: now, newRunID: "other", newMissID: "x")
        store.attempts = PinAttempts(stored: theirs.stored)

        takeBack(store, &old)

        #expect(store.attempts == PinAttempts(stored: theirs.stored))
    }
}
