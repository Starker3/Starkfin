//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The remote's − and + beside the volume slider (NER-1033): each sends `SetVolume` one step from the level shown,
/// within 0–100. They show only where the slider does (`CompanionRemoteList`).
public enum CompanionVolumeStep {

    public enum Direction: Equatable, Sendable {
        case down
        case up
    }

    /// One percent.
    public static let step = 1

    /// The level one step from `level` (the slider's: a TV that hasn't said reads as 0), clamped to 0–100 first; `nil`
    /// at that end, where the button does nothing.
    public static func level(from level: Int?, direction: Direction) -> Int? {
        let current = min(100, max(0, level ?? 0))
        let next = min(100, max(0, current + (direction == .up ? step : -step)))

        return next == current ? nil : next
    }
}

public extension CompanionCopy {

    static let volumeDown = "Volume down"
    static let volumeUp = "Volume up"
}
