//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The "Ends at" part of the detail page's details line (spec 5.4).
public enum EndsAtFormatter {

    private static let ticksPerSecond: Double = 10_000_000

    /// When playback would end if started now: the remaining runtime (runtime minus the resume
    /// position) added to `now`. `nil` without a runtime, or when nothing is left to watch.
    public static func endDate(now: Date, runtimeTicks: Int?, playbackPositionTicks: Int?) -> Date? {
        guard let runtimeTicks, runtimeTicks > 0 else { return nil }

        let position = max(playbackPositionTicks ?? 0, 0)
        let remaining = runtimeTicks - position
        guard remaining > 0 else { return nil }

        return now.addingTimeInterval(Double(remaining) / ticksPerSecond)
    }

    /// "Ends at 22:42" (or "Ends at 10:42 PM"), in the given locale's short time style.
    public static func label(
        now: Date,
        runtimeTicks: Int?,
        playbackPositionTicks: Int?,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String? {
        guard let end = endDate(now: now, runtimeTicks: runtimeTicks, playbackPositionTicks: playbackPositionTicks) else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        return "Ends at \(end.formatted(style))"
    }
}
