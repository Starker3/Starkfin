//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit

/// A Quality choice from a phone's remote, or any Jellyfin remote (NER-1028): `SetMaxStreamingBitrate`, taken the way
/// this TV's own Quality chips take a pick (`StarkfinQualitySupplement`) rather than upstream's `setBitrate`:
/// - the nearest ladder step at or below the bitrate, or Original (`QualityLadder.option(forRemoteBitrate:)`);
/// - while the slow-line question is up (`StarkfinQualityPrompt`), it answers it, which plays at that step and
///   remembers it;
/// - otherwise the stream reloads where it is (`StarkfinQuality.choose`), and the step is remembered for the movie or
///   season once its stream starts (`StarkfinQuality.pickDidStart`). The current step, or a player that can't take a
///   pick, does nothing (plan ruling Q9).
@MainActor
enum StarkfinRemoteQuality {

    static func apply(bitrate: Int, to mediaSession: MediaSession?) {
        let option = QualityLadder.option(forRemoteBitrate: bitrate)

        if StarkfinQualityPrompt.shared.request != nil {
            StarkfinQualityPrompt.shared.answer(option)
            return
        }

        guard let mediaSession,
              option != StarkfinQuality.option(in: mediaSession.intent.configuration),
              mediaSession.canControlPlayback || mediaSession.starkfinIsStartingStream
        else { return }

        StarkfinQuality.choose(option, in: mediaSession)
    }

    /// QA only (plan ruling Q8): with `-StarkfinQASlowLine YES` in a Debug build, the start rules see Original and a
    /// line measured at 0.1 Mbps, so the slow-line question shows for any file with nothing remembered (staging's test
    /// files are small). Release builds return `decision` as it is.
    static func qaDecision(
        _ decision: StartQuality.Decision,
        remembered: QualityOption?,
        fileBitrate: Int?
    ) -> StartQuality.Decision {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "StarkfinQASlowLine") {
            return StartQuality.decide(
                remembered: remembered,
                setting: .original,
                fileBitrate: fileBitrate,
                measuredBitrate: 100_000
            )
        }
        #endif
        return decision
    }
}
