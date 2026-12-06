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

struct PlaybackStallAdviceTests {

    private func load(others: Int, headroomMB: Int = 1800, thermal: DeviceThermalState = .nominal) -> DeviceLoad {
        DeviceLoad(othersPercent: others, appPercent: 10, appHeadroomMB: headroomMB, thermal: thermal)
    }

    private let calm = [DeviceLoad](
        repeating: DeviceLoad(othersPercent: 13, appPercent: 11, appHeadroomMB: 1870, thermal: .nominal),
        count: 3
    )

    // MARK: CPU maths

    @Test
    func `load splits the device's busy share into the app's and everything else's`() {
        // 3 cores, 5 s: 1500 ticks at 100 Hz. 375 busy = 25%. The app used 0.5 s of CPU = 0.5 / (5 × 3) = 3.3%.
        let earlier = CPUTicks(busy: 1000, total: 10000)
        let later = CPUTicks(busy: 1375, total: 11500)

        let result = DeviceLoad.cpu(from: earlier, to: later, appCPUSeconds: 0.5, elapsedSeconds: 5, cores: 3)

        #expect(result?.devicePercent == 25)
        #expect(result?.appPercent == 3)
        #expect(result?.othersPercent == 22)
    }

    @Test
    func `no load without elapsed ticks or when the counters went back`() {
        let ticks = CPUTicks(busy: 100, total: 1000)

        #expect(DeviceLoad.cpu(from: ticks, to: ticks, appCPUSeconds: 0, elapsedSeconds: 5, cores: 3) == nil)
        #expect(DeviceLoad.cpu(from: ticks, to: CPUTicks(busy: 50, total: 900), appCPUSeconds: 0, elapsedSeconds: 5, cores: 3) == nil)
        #expect(DeviceLoad.cpu(from: CPUTicks(busy: 0, total: 0), to: ticks, appCPUSeconds: 0, elapsedSeconds: 0, cores: 3) == nil)
    }

    @Test
    func `everything else never goes below zero`() {
        // The app's share is measured differently and can come out a little above the device's.
        let result = DeviceLoad.cpu(
            from: CPUTicks(busy: 0, total: 0),
            to: CPUTicks(busy: 100, total: 1000),
            appCPUSeconds: 2,
            elapsedSeconds: 5,
            cores: 3
        )

        #expect(result?.othersPercent == 0)
    }

    // MARK: Busy

    @Test
    func `busy when everything else averages 45 percent or more`() {
        #expect(!PlaybackStallAdvice.isBusy([load(others: 26), load(others: 30), load(others: 40)]))
        #expect(PlaybackStallAdvice.isBusy([load(others: 40), load(others: 45), load(others: 50)]))
    }

    @Test
    func `only the last three samples count`() {
        let old = [load(others: 90), load(others: 90), load(others: 90)]

        #expect(!PlaybackStallAdvice.isBusy(old + calm))
        #expect(PlaybackStallAdvice.isBusy(calm + old))
    }

    @Test
    func `busy when hot or short of memory`() {
        #expect(PlaybackStallAdvice.isBusy(calm + [load(others: 10, thermal: .serious)]))
        #expect(PlaybackStallAdvice.isBusy(calm + [load(others: 10, thermal: .critical)]))
        #expect(!PlaybackStallAdvice.isBusy(calm + [load(others: 10, thermal: .fair)]))
        #expect(PlaybackStallAdvice.isBusy(calm + [load(others: 10, headroomMB: 149)]))
    }

    @Test
    func `unknown headroom is not low memory`() {
        // The simulator reports 0.
        #expect(!PlaybackStallAdvice.isBusy(calm + [load(others: 10, headroomMB: 0)]))
    }

    @Test
    func `not busy without samples`() {
        #expect(!PlaybackStallAdvice.isBusy([]))
    }

    // MARK: Notice

    @Test
    func `nothing for a short stall, then a spinner`() {
        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(2), serverReachable: nil, loads: calm) == .none)
        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(3), serverReachable: nil, loads: calm) == .waiting)
        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(9), serverReachable: false, loads: calm) == .waiting)
    }

    @Test
    func `after 10 seconds an unreachable server is the reason`() {
        let busy = [load(others: 80), load(others: 80), load(others: 80)]

        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(10), serverReachable: false, loads: calm) == .serverUnreachable)
        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(10), serverReachable: false, loads: busy) == .serverUnreachable)
    }

    @Test
    func `after 10 seconds a busy TV is the reason when the server answers`() {
        let busy = [load(others: 80), load(others: 80), load(others: 80)]

        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(10), serverReachable: true, loads: busy) == .deviceBusy)
        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(10), serverReachable: true, loads: calm) == .waiting)
    }

    @Test
    func `before the ping answers only a busy TV is shown`() {
        let busy = [load(others: 80), load(others: 80), load(others: 80)]

        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(12), serverReachable: nil, loads: busy) == .deviceBusy)
        #expect(PlaybackStallAdvice.notice(stalledFor: .seconds(12), serverReachable: nil, loads: calm) == .waiting)
    }

    // MARK: Messages

    @Test
    func `messages`() {
        #expect(StallNotice.none.message == nil)
        #expect(StallNotice.waiting.message == nil)
        #expect(StallNotice.serverUnreachable.message == "Can't reach the server. Reconnecting…")
        #expect(StallNotice.deviceBusy.message == "Your Apple TV is busy. Restarting it may help.")
    }

    @Test
    func `failure alert names an unreachable server`() {
        #expect(PlaybackStallAdvice.failureMessage(serverReachable: false, fallback: "Unable to load this item")
            == "Can't reach the server. Check the server and network, then try again.")
        #expect(PlaybackStallAdvice
            .failureMessage(serverReachable: true, fallback: "Unable to load this item") == "Unable to load this item")
        #expect(PlaybackStallAdvice
            .failureMessage(serverReachable: nil, fallback: "Unable to load this item") == "Unable to load this item")
    }
}
