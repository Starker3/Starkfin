//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// How long to wake Bluetooth headphones before un-pausing (NER-889). AirPods drop their audio link
/// after a while with nothing to play, and the first seconds after resuming were lost while it came
/// back. Pause stays instant; only a resume to Bluetooth after a longer pause waits.
public enum BluetoothResume {

    /// Shorter pauses keep the link up, so they resume at once. A first guess; the TV log records
    /// every Bluetooth resume to tune it.
    public static let pauseThreshold: Duration = .seconds(3)
    /// Silence played to the headphones before the picture and sound start together.
    public static let wakeDuration: Duration = .milliseconds(1200)

    /// - Parameters:
    ///   - pausedFor: How long playback was paused; `nil` when it wasn't (first start, after a seek).
    ///   - isBluetooth: The audio output is Bluetooth (AirPods, other headphones).
    /// - Returns: The silence to play before un-pausing, or `nil` to resume at once.
    public static func wait(pausedFor: Duration?, isBluetooth: Bool) -> Duration? {
        guard isBluetooth, let pausedFor, pausedFor >= pauseThreshold else { return nil }

        return wakeDuration
    }
}
