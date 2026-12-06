//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// How long Starkfin can be in the background before Who's Watching shows again (spec 5.6).
/// Raw values are persisted, so don't rename them.
public enum InactivityThreshold: String, CaseIterable, Identifiable, Sendable {

    case off
    case oneHour
    case fourHours
    case eightHours
    case twentyFourHours

    public static let `default`: InactivityThreshold = .fourHours

    public var id: String {
        rawValue
    }

    /// `nil` means never re-prompt.
    public var interval: TimeInterval? {
        switch self {
        case .off: nil
        case .oneHour: 3600
        case .fourHours: 4 * 3600
        case .eightHours: 8 * 3600
        case .twentyFourHours: 24 * 3600
        }
    }

    public var title: String {
        switch self {
        case .off: "Off"
        case .oneHour: "1 hour"
        case .fourHours: "4 hours"
        case .eightHours: "8 hours"
        case .twentyFourHours: "24 hours"
        }
    }
}

/// What the player is doing when the app comes back, for the inactivity check.
public enum InactivityPlayback: Equatable, Sendable {

    /// No player session.
    case noSession
    /// A session that is paused. The app pauses video when it goes to the background.
    case paused
    /// A session that is playing, such as audio or Picture in Picture that kept going in the background.
    case playing
}

/// Whether coming back to the foreground shows Who's Watching (spec 5.6).
public enum InactivityPolicy {

    /// `true` only when the app was last active more than `threshold` ago. Never while something is
    /// playing (kept from upstream's background sign-out), and never when the clock moved backwards.
    /// A paused session doesn't count as playing (review 5): a film paused at night would otherwise keep
    /// that profile signed in the next morning. Signing out stops the session, and its stop report saves
    /// the resume position on the server.
    public static func shouldShowWhosWatching(
        lastActive: Date,
        now: Date,
        threshold: InactivityThreshold,
        playback: InactivityPlayback
    ) -> Bool {
        guard let interval = threshold.interval, playback != .playing else { return false }

        return now.timeIntervalSince(lastActive) > interval
    }
}

/// Whether Who's Watching is due, decided once per return from the background (review S1). Whichever
/// runs first after the app comes back, the foreground or a deep link that woke it, uses up the check, so
/// a link that arrives later, while the app is in front, never signs the profile out however old the
/// background stamp is. A cold launch has nothing pending: it already starts on Who's Watching.
public struct InactivityCheck: Equatable, Sendable {

    public private(set) var isPending = false

    public init() {}

    public mutating func didEnterBackground() {
        isPending = true
    }

    /// `InactivityPolicy` for the first call after a background, `false` after that. `lastActive` is the
    /// background stamp; `nil` (never stamped) doesn't prompt.
    public mutating func shouldShowWhosWatching(
        lastActive: Date?,
        now: Date,
        threshold: InactivityThreshold,
        playback: InactivityPlayback
    ) -> Bool {
        guard isPending else { return false }

        isPending = false

        guard let lastActive else { return false }

        return InactivityPolicy.shouldShowWhosWatching(
            lastActive: lastActive,
            now: now,
            threshold: threshold,
            playback: playback
        )
    }
}
