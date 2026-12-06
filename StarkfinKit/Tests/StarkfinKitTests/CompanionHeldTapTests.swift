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

/// A remote tap held over reads that haven't caught up with it (plan ruling P14, revised in Task 5's QA and review):
/// Jellyfin answers with the TV's last report, a second or three behind the TV.
struct CompanionHeldTapTests {

    private let now = CompanionFixtures.now
    private let second = CompanionRemote.ticksPerSecond

    private func playing(
        at seconds: Int,
        isPaused: Bool = false,
        nowPlaying: CompanionNowPlaying? = CompanionFixtures.episode,
        checkIn: Date? = nil
    ) -> CompanionSession {
        CompanionFixtures.session(
            lastPlaybackCheckIn: checkIn,
            nowPlaying: nowPlaying,
            playState: CompanionPlayState(positionTicks: seconds * second, isPaused: isPaused)
        )
    }

    /// A hold made `readAt` seconds after the last read, which answered at `now`.
    private func hold(
        read: CompanionSession,
        tap: (inout CompanionSession) -> Void,
        after seconds: TimeInterval = 0.8
    ) -> CompanionHeldTap {
        var tapped = read
        tap(&tapped)
        return CompanionRemote.heldTap(read: read, tapped: tapped, readAt: now, now: now.addingTimeInterval(seconds))
    }

    @Test
    func `a hold lasts 5 seconds from the tap`() {
        let held = hold(read: playing(at: 100)) { $0.playState.isPaused = true }
        #expect(held.until == now.addingTimeInterval(0.8 + 5))

        let stale = [playing(at: 101)]

        let during = CompanionRemote.applyingHold(held, to: stale, readAt: held.until.addingTimeInterval(-0.1))
        #expect(during.targets[0].playState.isPaused)
        #expect(during.hold == held)

        let after = CompanionRemote.applyingHold(held, to: stale, readAt: held.until)
        #expect(after.targets == stale)
        #expect(after.hold == nil)
    }

    @Test
    func `another title, or nothing playing, ends the hold`() {
        let held = hold(read: playing(at: 100)) { $0.playState.isPaused = true }

        let next = [playing(at: 0, nowPlaying: CompanionFixtures.movie)]
        #expect(CompanionRemote.applyingHold(held, to: next, readAt: now.addingTimeInterval(2)) == (next, nil))

        let stopped = [playing(at: 0, nowPlaying: nil)]
        #expect(CompanionRemote.applyingHold(held, to: stopped, readAt: now.addingTimeInterval(2)) == (stopped, nil))
    }

    @Test
    func `a TV the read didn't list keeps its hold until it ends`() {
        let held = hold(read: playing(at: 100)) { $0.playState.isPaused = true }
        let other = [CompanionFixtures.session(id: "kitchen", deviceID: "tvOS_kitchen", nowPlaying: CompanionFixtures.movie)]

        #expect(CompanionRemote.applyingHold(held, to: other, readAt: now.addingTimeInterval(2)) == (other, held))
    }

    @Test
    func `a pause holds where the TV was at the tap`() {
        let held = hold(read: playing(at: 100)) { $0.playState.isPaused = true }
        #expect(held.session.playState.positionTicks == 100 * second + 8_000_000)

        let applied = CompanionRemote.applyingHold(held, to: [playing(at: 103)], readAt: now.addingTimeInterval(3))
        #expect(applied.targets[0].playState.isPaused)
        #expect(applied.targets[0].playState.positionTicks == 100 * second + 8_000_000)
    }

    @Test
    func `a playing position runs on from when it was read`() {
        // A track change while playing keeps the read's position, which was the TV's at the read.
        let held = hold(read: playing(at: 100)) { $0.playState.audioStreamIndex = 2 }
        #expect(held.positionAt == now)

        let applied = CompanionRemote.applyingHold(held, to: [playing(at: 101)], readAt: now.addingTimeInterval(3))
        #expect(applied.targets[0].playState.positionTicks == 103 * second)
        #expect(applied.targets[0].playState.audioStreamIndex == 2)
        #expect(!applied.targets[0].playState.isPaused)
    }

    @Test
    func `a seek holds from the tap`() {
        let held = hold(read: playing(at: 100)) { $0.playState.positionTicks = 600 * second }
        #expect(held.positionAt == now.addingTimeInterval(0.8))

        let applied = CompanionRemote.applyingHold(held, to: [playing(at: 101)], readAt: now.addingTimeInterval(2.8))
        #expect(applied.targets[0].playState.positionTicks == 602 * second)
    }

    @Test
    func `Play from paused runs on from the tap`() {
        let held = hold(read: playing(at: 100, isPaused: true)) { $0.playState.isPaused = false }
        #expect(held.positionAt == now.addingTimeInterval(0.8))
        #expect(held.session.playState.positionTicks == 100 * second)

        let applied = CompanionRemote.applyingHold(held, to: [playing(at: 100, isPaused: true)], readAt: now.addingTimeInterval(2.8))
        #expect(!applied.targets[0].playState.isPaused)
        #expect(applied.targets[0].playState.positionTicks == 102 * second)
    }

    @Test
    func `a report 2 seconds after the TV's last one before the tap ends the hold, and the TV's report shows`() {
        // The TV holds the phone's commands while its question shows: Play and Forward 30 changed nothing there.
        let lastReport = now.addingTimeInterval(-1)
        let held = hold(read: playing(at: 0, isPaused: true, checkIn: lastReport)) { $0.playState.isPaused = false }
        #expect(held.checkInAtTap == lastReport)

        let after = playing(at: 0, isPaused: true, checkIn: lastReport.addingTimeInterval(CompanionHeldTap.reportSeconds))

        let applied = CompanionRemote.applyingHold(held, to: [after], readAt: now.addingTimeInterval(1.5))
        #expect(applied.targets == [after])
        #expect(applied.hold == nil)
    }

    @Test
    func `the same report, or one less than 2 seconds after it, keeps the hold`() {
        let lastReport = now.addingTimeInterval(-1)
        let held = hold(read: playing(at: 100, checkIn: lastReport)) { $0.playState.isPaused = true }

        let same = playing(at: 101, checkIn: lastReport)
        #expect(CompanionRemote.applyingHold(held, to: [same], readAt: now.addingTimeInterval(3)).hold == held)

        let justAfter = playing(at: 101, checkIn: lastReport.addingTimeInterval(CompanionHeldTap.reportSeconds - 0.5))
        #expect(CompanionRemote.applyingHold(held, to: [justAfter], readAt: now.addingTimeInterval(3)).hold == held)

        let none = playing(at: 101)
        #expect(CompanionRemote.applyingHold(held, to: [none], readAt: now.addingTimeInterval(3)).hold == held)
    }

    @Test
    func `with no report before the tap, the hold lasts its 5 seconds`() {
        let held = hold(read: playing(at: 100)) { $0.playState.isPaused = true }
        #expect(held.checkInAtTap == nil)

        let reported = [playing(at: 101, checkIn: now.addingTimeInterval(30))]

        let during = CompanionRemote.applyingHold(held, to: reported, readAt: held.until.addingTimeInterval(-0.1))
        #expect(during.targets[0].playState.isPaused)
        #expect(during.hold == held)

        #expect(CompanionRemote.applyingHold(held, to: reported, readAt: held.until).hold == nil)
    }

    @Test(arguments: [-30.0, -2.0, 0.0, 2.0, 30.0])
    func `a phone clock off from the server's ends the hold at the same report`(skew: TimeInterval) {
        // The check-ins are the server's clock; the reads and the tap are the phone's, `skew` seconds off.
        let lastReport = now.addingTimeInterval(-1)
        let phoneNow = now.addingTimeInterval(skew)

        let read = playing(at: 100, checkIn: lastReport)
        var tapped = read
        tapped.playState.isPaused = true
        let held = CompanionRemote.heldTap(read: read, tapped: tapped, readAt: phoneNow, now: phoneNow.addingTimeInterval(0.8))

        let early = playing(at: 101, checkIn: lastReport.addingTimeInterval(1.5))
        #expect(CompanionRemote.applyingHold(held, to: [early], readAt: phoneNow.addingTimeInterval(2)).hold == held)

        let later = playing(at: 101, checkIn: lastReport.addingTimeInterval(CompanionHeldTap.reportSeconds))
        #expect(CompanionRemote.applyingHold(held, to: [later], readAt: phoneNow.addingTimeInterval(3)).hold == nil)
    }

    @Test
    func `no hold changes nothing`() {
        let read = [playing(at: 100)]

        #expect(CompanionRemote.applyingHold(nil, to: read, readAt: now) == (read, nil))
    }
}
