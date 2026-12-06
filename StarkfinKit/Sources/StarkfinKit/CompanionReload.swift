//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The TV restarting the stream after a remote command that changes it (quality, audio, subtitles). While it loads,
/// Jellyfin lists the TV with nothing playing for a few seconds; the remote keeps the title and says "Loading…"
/// instead of "Nothing is playing" (NER-1031, owner 22 Nov).
public struct CompanionReload: Equatable, Sendable {

    /// How long a TV may show nothing playing and still count as reloading.
    public static let timeoutSeconds: TimeInterval = 10

    /// The TV as it was when the command was sent: the title the remote keeps showing.
    public var session: CompanionSession
    /// When the command was sent.
    public var since: Date

    /// The TV's last report (`lastPlaybackCheckIn`, the server's time) as read when the command was sent. Until the TV
    /// reports again, a read showing the item is the old stream: Jellyfin lists it until the TV's stop report is
    /// handled, which waits for the old transcode to be killed (1.5 s on staging), so the reload stays (owner 22 Nov).
    public var checkInAtCommand: Date? {
        session.lastPlaybackCheckIn
    }

    public init(session: CompanionSession, since: Date) {
        self.session = session
        self.since = since
    }

    /// Whether the TV restarts its stream after a general command of this name.
    public static func startsReload(command: String) -> Bool {
        ["SetMaxStreamingBitrate", "SetAudioStreamIndex", "SetSubtitleStreamIndex"].contains(command)
    }
}

public extension CompanionRemote {

    /// The reload for a stream-changing command sent at `now` to `session`; `nil` when it plays nothing.
    static func reload(for session: CompanionSession, now: Date) -> CompanionReload? {
        guard session.nowPlaying != nil else { return nil }

        return CompanionReload(session: session, since: now)
    }

    /// `targets` from a read at `readAt`, with the reloading TV keeping its title, and the reload to keep. "Loading…"
    /// (`isReloading`) shows only while a read lists the TV with nothing playing, or doesn't list it; a read showing the
    /// item shows the TV as it is. The reload ends at a read that shows another item, or the item with a report later
    /// than `checkInAtCommand` (any report, for a TV that had none), and at `timeoutSeconds` (that read shows as it
    /// is). A TV the read didn't list keeps the title until then. A Stop from the phone clears the reload (the caller
    /// drops it), as does the TV's own stop when no command is pending (no reload exists then).
    static func applyingReload(
        _ reload: CompanionReload?,
        to targets: [CompanionSession],
        readAt: Date
    ) -> (targets: [CompanionSession], reload: CompanionReload?, isReloading: Bool) {
        guard let reload, reload.session.nowPlaying != nil,
              readAt.timeIntervalSince(reload.since) < CompanionReload.timeoutSeconds
        else { return (targets, nil, false) }

        var targets = targets

        guard let index = targets.firstIndex(where: { $0.deviceID == reload.session.deviceID }) else {
            targets.append(reload.session)
            return (targets, reload, true)
        }

        // The TV shows an item: another one, or this one reported since the command, is true.
        if let item = targets[index].nowPlaying {
            guard item.itemID == reload.session.nowPlaying?.itemID, let before = reload.checkInAtCommand else {
                return (targets, nil, false)
            }

            if let reported = targets[index].lastPlaybackCheckIn, reported > before {
                return (targets, nil, false)
            }

            // The old stream, still listed (or a track changed in place): the TV as it is, controls included, and
            // the reload kept for a gap that may follow (coordinator, owner 22 Nov).
            return (targets, reload, false)
        }

        // Nothing playing, or another session for the device: the new session's id, the old title.
        targets[index].nowPlaying = reload.session.nowPlaying
        targets[index].playState = reload.session.playState
        return (targets, reload, true)
    }
}
