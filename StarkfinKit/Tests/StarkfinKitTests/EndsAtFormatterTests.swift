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

struct EndsAtFormatterTests {

    /// 2026-10-28 21:00:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_221_200)
    private let utc = TimeZone(identifier: "UTC")!

    @Test
    func `adds the full runtime when not started`() {
        let end = EndsAtFormatter.endDate(now: now, runtimeTicks: 70_800_000_000, playbackPositionTicks: nil)
        #expect(end == now.addingTimeInterval(7080))
    }

    @Test
    func `subtracts the resume position`() {
        // 1h 58m runtime, 1h 30m watched: 28 minutes left.
        let end = EndsAtFormatter.endDate(now: now, runtimeTicks: 70_800_000_000, playbackPositionTicks: 54_000_000_000)
        #expect(end == now.addingTimeInterval(1680))
    }

    @Test
    func `nil without runtime or when finished`() {
        #expect(EndsAtFormatter.endDate(now: now, runtimeTicks: nil, playbackPositionTicks: nil) == nil)
        #expect(EndsAtFormatter.endDate(now: now, runtimeTicks: 0, playbackPositionTicks: nil) == nil)
        #expect(EndsAtFormatter.endDate(now: now, runtimeTicks: 100, playbackPositionTicks: 100) == nil)
        #expect(EndsAtFormatter.endDate(now: now, runtimeTicks: 100, playbackPositionTicks: 250) == nil)
    }

    @Test
    func `ignores negative positions`() {
        let end = EndsAtFormatter.endDate(now: now, runtimeTicks: 600_000_000, playbackPositionTicks: -5)
        #expect(end == now.addingTimeInterval(60))
    }

    @Test
    func `label uses the locales short time`() {
        let label = EndsAtFormatter.label(
            now: now,
            runtimeTicks: 70_800_000_000,
            playbackPositionTicks: nil,
            locale: Locale(identifier: "en_GB"),
            timeZone: utc
        )
        #expect(label == "Ends at 22:58")
    }

    @Test
    func `label in twelve hour locales`() throws {
        let label = try #require(EndsAtFormatter.label(
            now: now,
            runtimeTicks: 70_800_000_000,
            playbackPositionTicks: nil,
            locale: Locale(identifier: "en_US"),
            timeZone: utc
        ))
        // en_US puts a narrow no-break space before "PM", so check the ends.
        #expect(label.hasPrefix("Ends at 10:58"))
        #expect(label.hasSuffix("PM"))
    }

    @Test
    func `no label when nothing is left`() {
        #expect(EndsAtFormatter.label(now: now, runtimeTicks: nil, playbackPositionTicks: nil) == nil)
    }
}
