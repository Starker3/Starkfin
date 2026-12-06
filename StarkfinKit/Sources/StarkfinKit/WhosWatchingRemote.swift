//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What the Apple TV does with a phone's remote command (NER-1032).
public enum WhosWatchingRemoteAction: Equatable, Sendable {

    /// As usual: Who's Watching isn't showing, or the command keeps its own checks.
    case handle
    /// Nothing.
    case ignore
    /// Who's Watching's checks for the signed-in profile first; the right PIN (or none needed) opens it and plays.
    case askThenPlay
}

/// How a held play opens the signed-in profile.
public enum WhosWatchingRemoteOpen: Equatable, Sendable {

    /// No PIN and no profile lock: open and play.
    case openNow
    /// The TV's own prompts first, as picking the tile asks them.
    case ask
    /// A check is needed but the TV can't show a prompt: nothing plays.
    case refuse
}

/// A phone's remote while the Apple TV shows Who's Watching (NER-1032, owner 23 Nov): the TV asks, then plays.
/// The TV's session stays signed in to the last profile while its sidebar shows Who's Watching, so remote commands
/// still arrive. A play waits behind Who's Watching's own checks for that profile (its PIN, the household PIN when
/// "Ask for household PIN to open this account" is on, the profile lock); every other command does nothing.
public enum WhosWatchingRemoteRules {

    /// Jellyfin's `PlayCommand` names that start playback.
    static let startingPlayCommands: Set<String> = ["PlayNow", "PlayShuffle", "PlayInstantMix"]
    /// Jellyfin's `GeneralCommandType` names that start playback.
    static let startingGeneralCommands: Set<String> = ["PlayMediaSource", "PlayTrailers"]

    /// `command` is Jellyfin's `PlayCommand` name; upstream plays a command without one as `PlayNow`. PlayNext and
    /// PlayLast only queue, so they do nothing here.
    public static func playAction(command: String?, isWhosWatching: Bool) -> WhosWatchingRemoteAction {
        guard isWhosWatching else { return .handle }
        guard let command else { return .askThenPlay }

        return startingPlayCommands.contains(command) ? .askThenPlay : .ignore
    }

    /// `name` is Jellyfin's `GeneralCommandType` name. A phone's profile switch request (`SendString`) keeps its own
    /// checks (NER-1026).
    public static func generalAction(name: String?, isWhosWatching: Bool) -> WhosWatchingRemoteAction {
        guard isWhosWatching else { return .handle }
        guard let name else { return .ignore }

        if name == "SendString" {
            return .handle
        }
        return startingGeneralCommands.contains(name) ? .askThenPlay : .ignore
    }

    /// Pause, seek, Stop and the rest: nothing is playing while Who's Watching shows.
    public static func playstateAction(isWhosWatching: Bool) -> WhosWatchingRemoteAction {
        isWhosWatching ? .ignore : .handle
    }

    /// `asksPin`: picking the profile's tile would ask for a PIN (its lock badge's rule, or a household profile's PIN
    /// on the server). `isLocked`: a profile lock is in force. `canAsk`: the TV's root PIN prompt is ready.
    public static func open(asksPin: Bool, isLocked: Bool, canAsk: Bool) -> WhosWatchingRemoteOpen {
        guard asksPin || isLocked else { return .openNow }

        return canAsk ? .ask : .refuse
    }

    /// After a failed PIN (as Who's Watching, and the profile switch's controller ruling C9): only a plain wrong PIN
    /// asks again, while no wrong-PIN wait runs and Who's Watching still shows. Anything else ends it, with nothing
    /// played.
    public static func asksAgain(after failure: TVSwitchPinFailure, isWaitRunning: Bool, isStillShowing: Bool) -> Bool {
        failure == .wrongPin && !isWaitRunning && isStillShowing
    }
}
