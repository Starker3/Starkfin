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

struct InactivityPolicyTests {

    /// 2026-10-28 21:00:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_221_200)

    private func lastActive(hoursAgo hours: Double) -> Date {
        now.addingTimeInterval(-hours * 3600)
    }

    @Test
    func `prompts after more than the threshold`() {
        let result = InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive(hoursAgo: 4.01),
            now: now,
            threshold: .fourHours,
            playback: .noSession
        )
        #expect(result)
    }

    @Test
    func `no prompt at or under the threshold`() {
        for hours in [0, 1, 3.99, 4] {
            let result = InactivityPolicy.shouldShowWhosWatching(
                lastActive: lastActive(hoursAgo: hours),
                now: now,
                threshold: .fourHours,
                playback: .noSession
            )
            #expect(!result, "\(hours)h")
        }
    }

    @Test
    func `off never prompts`() {
        let result = InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive(hoursAgo: 1000),
            now: now,
            threshold: .off,
            playback: .noSession
        )
        #expect(!result)
    }

    @Test
    func `never prompts over playback that is still playing`() {
        let result = InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive(hoursAgo: 30),
            now: now,
            threshold: .oneHour,
            playback: .playing
        )
        #expect(!result)
    }

    /// Review 5: a film paused at night doesn't keep that profile signed in the next morning.
    @Test
    func `a paused session prompts after the threshold like no session`() {
        let overThreshold = InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive(hoursAgo: 9),
            now: now,
            threshold: .fourHours,
            playback: .paused
        )
        let underThreshold = InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive(hoursAgo: 3),
            now: now,
            threshold: .fourHours,
            playback: .paused
        )
        let off = InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive(hoursAgo: 1000),
            now: now,
            threshold: .off,
            playback: .paused
        )
        #expect(overThreshold)
        #expect(!underThreshold)
        #expect(!off)
    }

    @Test
    func `a clock that moved backwards does not prompt`() {
        let result = InactivityPolicy.shouldShowWhosWatching(
            lastActive: now.addingTimeInterval(3600),
            now: now,
            threshold: .oneHour,
            playback: .noSession
        )
        #expect(!result)
    }

    @Test
    func `each threshold uses its own interval`() {
        let cases: [(InactivityThreshold, Double)] = [(.oneHour, 1), (.fourHours, 4), (.eightHours, 8), (.twentyFourHours, 24)]

        for (threshold, hours) in cases {
            let justOver = InactivityPolicy.shouldShowWhosWatching(
                lastActive: lastActive(hoursAgo: hours + 0.01),
                now: now,
                threshold: threshold,
                playback: .noSession
            )
            let justUnder = InactivityPolicy.shouldShowWhosWatching(
                lastActive: lastActive(hoursAgo: hours - 0.01),
                now: now,
                threshold: threshold,
                playback: .noSession
            )
            #expect(justOver, "\(threshold)")
            #expect(!justUnder, "\(threshold)")
        }
    }

    @Test
    func `settings options, titles and default`() {
        #expect(InactivityThreshold.allCases == [.off, .oneHour, .fourHours, .eightHours, .twentyFourHours])
        #expect(InactivityThreshold.allCases.map(\.title) == ["Off", "1 hour", "4 hours", "8 hours", "24 hours"])
        #expect(InactivityThreshold.default == .fourHours)
        #expect(InactivityThreshold.off.interval == nil)
    }

    @Test
    func `persisted raw values stay stable`() {
        #expect(InactivityThreshold.allCases.map(\.rawValue) == ["off", "oneHour", "fourHours", "eightHours", "twentyFourHours"])
    }
}

/// Review S1: the re-prompt is decided once per return from the background, not whenever a link arrives.
struct InactivityCheckTests {

    /// 2026-10-28 21:00:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_221_200)

    private var nineHoursAgo: Date {
        now.addingTimeInterval(-9 * 3600)
    }

    private func due(_ check: inout InactivityCheck, lastActive: Date?, playback: InactivityPlayback = .noSession) -> Bool {
        check.shouldShowWhosWatching(lastActive: lastActive, now: now, threshold: .fourHours, playback: playback)
    }

    @Test
    func `a link while the app is in front never prompts, however old the stamp`() {
        // Cold launch, or back in front and already checked: nothing pending.
        var check = InactivityCheck()

        #expect(!due(&check, lastActive: nineHoursAgo))
    }

    @Test
    func `the first check after a long background prompts, the next does not`() {
        var check = InactivityCheck()
        check.didEnterBackground()

        #expect(due(&check, lastActive: nineHoursAgo))
        // Whichever of the foreground and a link came second, and every later link.
        #expect(!due(&check, lastActive: nineHoursAgo))
        #expect(!check.isPending)
    }

    @Test
    func `a short background is checked once and cleared`() {
        var check = InactivityCheck()
        check.didEnterBackground()

        #expect(!due(&check, lastActive: now.addingTimeInterval(-60)))
        #expect(!check.isPending)
    }

    @Test
    func `each background arms one check`() {
        var check = InactivityCheck()

        check.didEnterBackground()
        _ = due(&check, lastActive: nineHoursAgo)
        check.didEnterBackground()

        #expect(due(&check, lastActive: nineHoursAgo))
    }

    @Test
    func `no stamp or playing playback does not prompt, and still uses up the check`() {
        var noStamp = InactivityCheck()
        noStamp.didEnterBackground()
        #expect(!due(&noStamp, lastActive: nil))
        #expect(!noStamp.isPending)

        var playing = InactivityCheck()
        playing.didEnterBackground()
        #expect(!due(&playing, lastActive: nineHoursAgo, playback: .playing))
        #expect(!playing.isPending)
    }

    @Test
    func `a paused session prompts once after a long background`() {
        var check = InactivityCheck()
        check.didEnterBackground()

        #expect(due(&check, lastActive: nineHoursAgo, playback: .paused))
        #expect(!due(&check, lastActive: nineHoursAgo, playback: .paused))
    }
}
