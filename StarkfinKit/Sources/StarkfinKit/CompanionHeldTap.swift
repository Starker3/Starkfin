//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A remote tap's result, held over the reads that come before the TV reports it (plan ruling P14, revised in Task 5's
/// QA). Jellyfin answers with the TV's last report, a second or three behind the TV (the Apple TV simulator: about
/// 2.5 s), so without the hold a pause showed Play, then Pause again, then Play.
public struct CompanionHeldTap: Equatable, Sendable {

    /// How long a tap outlasts reads that disagree with it.
    public static let holdSeconds: TimeInterval = 5
    /// How much later than the TV's last report before the tap a report counts as made with the tap known. Both are
    /// the server's times, so the phone's clock doesn't matter. Such a report ends the hold whatever it says: the TV's
    /// report shows, not the tap, so a tap the TV didn't act on (the Apple TV holds the phone's commands while its
    /// slow-line question shows) shows as it is.
    public static let reportSeconds: TimeInterval = 2

    /// The TV as the tap left it.
    public var session: CompanionSession
    /// When `session`'s position was the TV's: a playing TV's position runs on from then.
    public var positionAt: Date
    /// The hold ends at the first read at or after this.
    public var until: Date
    /// The TV's last report (`lastPlaybackCheckIn`, the server's time) as last read before the tap; `nil` without one,
    /// and the hold then lasts until `until`.
    public var checkInAtTap: Date?

    public init(session: CompanionSession, positionAt: Date, until: Date, checkInAtTap: Date? = nil) {
        self.session = session
        self.positionAt = positionAt
        self.until = until
        self.checkInAtTap = checkInAtTap
    }
}

public extension CompanionRemote {

    /// The hold for a tap made at `now` on `read`, the TV as the last read (at `readAt`) left it, which the tap changed
    /// to `tapped`. A playing TV's read position was its position at the read; a seek's, or Play from paused, is the
    /// TV's from the tap; a pause holds where the TV had run on to at the tap.
    static func heldTap(read: CompanionSession, tapped: CompanionSession, readAt: Date, now: Date) -> CompanionHeldTap {
        let readPosition = reportedPositionTicks(read)
        let wasPlaying = read.nowPlaying != nil && !read.playState.isPaused
        let keepsPosition = reportedPositionTicks(tapped) == readPosition

        var session = tapped
        var positionAt = now

        if wasPlaying, keepsPosition {
            if tapped.playState.isPaused {
                session.playState.positionTicks = readPosition + ticks(since: readAt, until: now)
            } else {
                session.playState.positionTicks = readPosition
                positionAt = readAt
            }
        }

        return CompanionHeldTap(
            session: session,
            positionAt: positionAt,
            until: now.addingTimeInterval(CompanionHeldTap.holdSeconds),
            checkInAtTap: read.lastPlaybackCheckIn
        )
    }

    /// `targets` from a read at `readAt`, with the held TV as the tap left it, and the hold to keep. The hold ends at
    /// `until`; at the first read whose report is `reportSeconds` or more later than the TV's last report before the
    /// tap (server time against server time), and that read shows as it is; or when the TV plays another title or
    /// nothing. A TV the read didn't list keeps it until then.
    static func applyingHold(
        _ hold: CompanionHeldTap?,
        to targets: [CompanionSession],
        readAt: Date
    ) -> (targets: [CompanionSession], hold: CompanionHeldTap?) {
        guard let hold, readAt < hold.until else { return (targets, nil) }
        guard let index = targets.firstIndex(where: { $0.deviceID == hold.session.deviceID }) else { return (targets, hold) }
        guard let itemID = hold.session.nowPlaying?.itemID, targets[index].nowPlaying?.itemID == itemID else { return (targets, nil) }

        if let before = hold.checkInAtTap, let reported = targets[index].lastPlaybackCheckIn,
           reported >= before.addingTimeInterval(CompanionHeldTap.reportSeconds)
        {
            return (targets, nil)
        }

        var playState = hold.session.playState
        if !playState.isPaused {
            playState.positionTicks = (playState.positionTicks ?? 0) + ticks(since: hold.positionAt, until: readAt)
        }

        var targets = targets
        targets[index].playState = playState
        return (targets, hold)
    }

    private static func ticks(since start: Date, until end: Date) -> Int {
        Int((max(0, end.timeIntervalSince(start)) * Double(ticksPerSecond)).rounded())
    }
}
