//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The TV this phone is connected to, remembered by its device id (spec §1): its session id changes when the TV app
/// restarts.
public struct CompanionLink: Equatable, Sendable {

    public var deviceID: String
    /// What the TV is called where a person reads it: "Apple TV · Kids".
    public var name: String
    /// The short kind, for the Play pill: "Apple TV". Falls back to `name`.
    public var kind: String
    /// Reads in a row that didn't list the TV.
    public var misses: Int
    /// Whether a read has listed the TV since the app started.
    public var hasBeenSeen: Bool

    public init(deviceID: String, name: String, kind: String? = nil, misses: Int = 0, hasBeenSeen: Bool = false) {
        self.deviceID = deviceID
        self.name = name
        self.kind = kind ?? name
        self.misses = misses
        self.hasBeenSeen = hasBeenSeen
    }
}

public enum CompanionLinkUpdate: Equatable, Sendable {
    /// Still connected: listed now, or missed fewer than `missesBeforeGone` reads in a row.
    case connected(CompanionLink)
    /// The connection ends, with this note when there is one.
    case ended(notice: String?)
}

/// Following the connected TV and pacing the reads (spec §1–§2; plan rulings P5 and P6).
public enum CompanionLinkRules {

    public static let missesBeforeGone = 3
    /// After a Play, sessions are read every second this long, so the "Playing on" bar comes promptly.
    public static let startingWindow: TimeInterval = 20
    public static let fastPollSeconds = 1
    public static let idlePollSeconds = 10

    /// After a successful read: listed, the TV keeps its connection under its current name; missing three reads in a
    /// row, the connection ends, with "Living Room is no longer available." only if a read had listed it since launch.
    public static func update(
        _ link: CompanionLink,
        targets: [CompanionSession],
        profiles: CompanionProfileNames = .none
    ) -> CompanionLinkUpdate {
        if let session = targets.first(where: { $0.deviceID == link.deviceID }) {
            return .connected(CompanionLink(
                deviceID: link.deviceID,
                name: CompanionTargets.title(of: session, profiles: profiles),
                kind: CompanionTargets.name(of: session),
                hasBeenSeen: true
            ))
        }

        var missing = link
        missing.misses += 1
        guard missing.misses >= missesBeforeGone else { return .connected(missing) }

        return .ended(notice: link.hasBeenSeen ? CompanionCopy.gone(name: link.name) : nil)
    }

    /// Seconds between reads, or `nil` for none: every second while a sheet or the bar shows and just after a Play;
    /// every 10 s while connected otherwise; none in the background.
    public static func pollSeconds(
        isAppActive: Bool,
        isConnected: Bool,
        isShowingSheet: Bool,
        isShowingBar: Bool,
        startingUntil: Date?,
        now: Date
    ) -> Int? {
        guard isAppActive else { return nil }

        if isShowingSheet || isShowingBar {
            return fastPollSeconds
        }
        if let startingUntil, now < startingUntil {
            return fastPollSeconds
        }
        return isConnected ? idlePollSeconds : nil
    }
}

/// The companion's words (spec §1–§2).
public enum CompanionCopy {

    public static let noTVs = "No TVs found. Open Starkfin on the TV, signed in to the same profile."
    /// The TV list in place of its spinner while no read has answered and the last one failed.
    public static let serverUnreachable = "Couldn't reach the server."
    public static let playOnMenuTitle = "Play on…"

    public static func gone(name: String) -> String {
        "\(name) is no longer available."
    }

    /// The spec's words, without a full stop (plan ruling P15).
    public static func unreachable(name: String) -> String {
        "Couldn't reach \(name)"
    }

    public static func playOn(name: String) -> String {
        "Play on \(name)"
    }

    public static func playingOn(name: String) -> String {
        "Playing on \(name)"
    }

    public static func nothingPlaying(name: String) -> String {
        "Nothing is playing on \(name)."
    }

    /// "This iPhone", "This iPad".
    public static func thisDevice(_ device: String) -> String {
        "This \(device)"
    }
}
