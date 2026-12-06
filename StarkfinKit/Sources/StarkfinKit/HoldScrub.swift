//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Which way a held left or right press runs the progress bar.
public enum HoldScrubDirection: Sendable {

    case backward
    case forward
}

/// What letting go of a left or right press does.
public enum HoldScrubRelease: Equatable, Sendable {

    /// A short click, or a hold that never moved the bar: the jump-length jump, as before.
    case jump
    /// A hold whose scrub is still open: one seek to where the bar stopped.
    case commit
    /// A hold whose scrub Back, Play/Pause or a click already ended: nothing more.
    case nothing
}

/// Hold to scrub on the Apple TV (NER-1044). Holding left or right runs the progress bar back or forward,
/// faster the longer it is held; letting go seeks once. While held the app moves the bar once a tick; the
/// video keeps playing and nothing seeks until the press ends.
public enum HoldScrub {

    /// A press held this long (seconds) is a hold, not a click.
    public static let holdThreshold: Double = 0.5
    /// How often the bar moves while held (seconds): four times a second, only while a press is held (A10X).
    public static let tickInterval: Double = 0.25

    /// The hold time (seconds) after which each step grows to 30 s, and then to a share of the runtime.
    private static let mediumAfter: Double = 1.5
    private static let fastAfter: Double = 3.5
    private static let slowStep: Double = 10
    private static let mediumStep: Double = 30
    /// The fastest step, as a share of the runtime: 2% (about 2.4 minutes of a two-hour film).
    private static let fastShare: Double = 0.02
    /// A hold forward stops this far (seconds) before the end, so that overshooting doesn't end the title and
    /// there is time to hold back again (a tester, on the living room TV, 26 Nov).
    public static let endMargin: Double = 10

    public static func isHold(heldFor seconds: Double) -> Bool {
        seconds >= holdThreshold
    }

    /// Only a title with a known, finite length has a bar to run.
    public static func canScrub(runtime: Double?) -> Bool {
        guard let runtime else { return false }

        return runtime.isFinite && runtime > 0
    }

    /// How far (seconds of video) the bar moves on one tick, `seconds` into the hold: 10 s, then 30 s after 1.5 s,
    /// then 2% of the runtime (never under 30 s) after 3.5 s.
    public static func step(heldFor seconds: Double, runtime: Double) -> Double {
        guard isHold(heldFor: seconds) else { return 0 }

        if seconds < mediumAfter {
            return slowStep
        }
        if seconds < fastAfter {
            return mediumStep
        }

        return max(mediumStep, runtime * fastShare)
    }

    /// The bar's next position, kept inside the title. Backward stops at the start. Forward stops `endMargin`
    /// before the end; a hold that starts inside that last stretch stays where it is.
    public static func nextPosition(
        from position: Double,
        direction: HoldScrubDirection,
        heldFor seconds: Double,
        runtime: Double
    ) -> Double {
        let end = max(runtime, 0)
        let position = min(max(position, 0), end)
        let step = step(heldFor: seconds, runtime: runtime)

        switch direction {
        case .backward:
            return max(position - step, 0)
        case .forward:
            let stop = max(end - endMargin, position)

            return min(position + step, stop)
        }
    }

    /// `startedScrub`: this press opened a scrub. `isScrubbing`: a scrub is still open when it ends.
    public static func release(startedScrub: Bool, isScrubbing: Bool) -> HoldScrubRelease {
        guard startedScrub else { return .jump }

        return isScrubbing ? .commit : .nothing
    }
}
