//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The player's progress labels (spec 5.5): elapsed time on the left, time left on the right.
/// "4:05" under an hour, "1:02:03" from an hour. Elapsed plus time left always adds up to the runtime.
public enum PlaybackTimeFormatter {

    /// "0:00", "4:05", "1:02:03". Negative and non-finite values show as "0:00".
    public static func clock(_ seconds: Double) -> String {
        let total = wholeSeconds(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60

        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(secs))"
        }
        return "\(minutes):\(twoDigits(secs))"
    }

    /// Time played so far, e.g. "12:34".
    public static func elapsed(position: Double) -> String {
        clock(position)
    }

    /// Time left, e.g. "-31:02". `nil` when the runtime is unknown.
    public static func remaining(position: Double, runtime: Double?) -> String? {
        guard let runtime, runtime.isFinite, runtime > 0 else { return nil }

        let left = max(0, wholeSeconds(runtime) - wholeSeconds(position))
        return "-" + clock(Double(left))
    }

    private static func wholeSeconds(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }

        return Int(seconds.rounded(.down))
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : String(value)
    }
}
