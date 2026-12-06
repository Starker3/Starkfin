//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinInactivity.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import Foundation

// StarkfinKit owns the type but can't import Defaults, so the app adds the storage conformance.
extension InactivityThreshold: @retroactive Defaults.Serializable {}

extension InactivityThreshold: Displayable {

    var displayTitle: String {
        title
    }
}

extension Defaults.Keys {

    /// Settings > Profiles (spec 5.6). App-wide, like the upstream background sign-out it replaces on tvOS.
    static let starkfinInactivityThreshold = Key<InactivityThreshold>(
        "starkfinInactivityThreshold",
        default: InactivityThreshold.default,
        suite: .appSuite
    )
}

@MainActor
extension UserSessionManager {

    /// Whether coming back to the foreground should show Who's Watching (spec 5.6). Decided once per return
    /// from the background (`InactivityCheck`): the foreground and a deep link that woke the app both ask,
    /// and whichever asks first gets the answer. A link while the app is already in front gets `false`.
    /// `appDidEnterBackground` stamps `backgroundTimeStamp`, so that's when the app was last active.
    /// A missing stamp means "don't prompt": a cold launch already shows Who's Watching.
    /// Never while a profile is locked (NER-935).
    func starkfinShouldShowWhosWatching(now: Date = .now) -> Bool {
        // Read the raw value: the typed key returns its default (`Date.now`) when nothing is stored.
        let stampKey = Defaults.Keys.backgroundTimeStamp
        let hasStamp = stampKey.suite.object(forKey: stampKey.name) != nil

        let isDue = starkfinInactivityCheck.shouldShowWhosWatching(
            lastActive: hasStamp ? Defaults[.backgroundTimeStamp] : nil,
            now: now,
            threshold: Defaults[.starkfinInactivityThreshold],
            playback: starkfinInactivityPlayback
        )

        // Starkfin profile lock: never while a profile is locked (NER-935). The check above is still used
        // up, so an unlock later doesn't re-ask for an old background.
        return isDue && ProfileLockRules.runsReAsk(lock: StarkfinProfileLockStore.activeLock())
    }

    /// Only a session that is playing skips the re-prompt; a paused one doesn't (review 5). The signed-out
    /// profile's session is then stopped by the sign-out, which sends the usual stop report. The requested
    /// state is read rather than the engine's, so a stream that is buffering still counts as playing.
    private var starkfinInactivityPlayback: InactivityPlayback {
        guard let session = mediaPlayerManager.currentSession, session.hasActivePlayback else { return .noSession }

        return session.playbackRequestStatus == .playing ? .playing : .paused
    }
}
