//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// A phone's remote while the Apple TV shows Who's Watching (NER-1032, owner 23 Nov): the TV asks, then plays. A
/// play waits behind Who's Watching's own checks for the signed-in profile; every other command does nothing.
struct WhosWatchingRemoteTests {

    // MARK: - Which commands

    @Test
    func `away from Who's Watching every command is handled as before`() {
        for command in ["PlayNow", "PlayNext", "PlayLast", "PlayShuffle", "PlayInstantMix", nil] {
            #expect(WhosWatchingRemoteRules.playAction(command: command, isWhosWatching: false) == .handle)
        }
        for name in ["PlayMediaSource", "PlayTrailers", "SetAudioStreamIndex", "SetMaxStreamingBitrate", "SendString", nil] {
            #expect(WhosWatchingRemoteRules.generalAction(name: name, isWhosWatching: false) == .handle)
        }
        #expect(WhosWatchingRemoteRules.playstateAction(isWhosWatching: false) == .handle)
    }

    @Test
    func `on Who's Watching the commands that start playback ask first`() {
        for command in ["PlayNow", "PlayShuffle", "PlayInstantMix"] {
            #expect(WhosWatchingRemoteRules.playAction(command: command, isWhosWatching: true) == .askThenPlay)
        }
        // Upstream plays a command without a name as PlayNow.
        #expect(WhosWatchingRemoteRules.playAction(command: nil, isWhosWatching: true) == .askThenPlay)
        #expect(WhosWatchingRemoteRules.generalAction(name: "PlayMediaSource", isWhosWatching: true) == .askThenPlay)
        #expect(WhosWatchingRemoteRules.generalAction(name: "PlayTrailers", isWhosWatching: true) == .askThenPlay)
    }

    @Test
    func `on Who's Watching queueing, transport, tracks, quality and navigation do nothing`() {
        #expect(WhosWatchingRemoteRules.playAction(command: "PlayNext", isWhosWatching: true) == .ignore)
        #expect(WhosWatchingRemoteRules.playAction(command: "PlayLast", isWhosWatching: true) == .ignore)
        #expect(WhosWatchingRemoteRules.playAction(command: "SomethingNew", isWhosWatching: true) == .ignore)
        #expect(WhosWatchingRemoteRules.playstateAction(isWhosWatching: true) == .ignore)

        for name in [
            "SetAudioStreamIndex", "SetSubtitleStreamIndex", "SetMaxStreamingBitrate", "DisplayContent", "SetVolume",
            "ToggleMute", "DisplayMessage", "SetShuffleQueue", nil,
        ] {
            #expect(WhosWatchingRemoteRules.generalAction(name: name, isWhosWatching: true) == .ignore)
        }
    }

    @Test
    func `a phone's profile switch request keeps its own checks on Who's Watching`() {
        #expect(WhosWatchingRemoteRules.generalAction(name: "SendString", isWhosWatching: true) == .handle)
    }

    // MARK: - Opening the profile

    @Test
    func `a profile without a PIN and no lock opens and plays at once`() {
        #expect(WhosWatchingRemoteRules.open(asksPin: false, isLocked: false, canAsk: true) == .openNow)
        #expect(WhosWatchingRemoteRules.open(asksPin: false, isLocked: false, canAsk: false) == .openNow)
    }

    @Test
    func `a PIN or a profile lock is asked on the TV first`() {
        #expect(WhosWatchingRemoteRules.open(asksPin: true, isLocked: false, canAsk: true) == .ask)
        #expect(WhosWatchingRemoteRules.open(asksPin: false, isLocked: true, canAsk: true) == .ask)
        #expect(WhosWatchingRemoteRules.open(asksPin: true, isLocked: true, canAsk: true) == .ask)
    }

    @Test
    func `a TV that can't ask plays nothing`() {
        #expect(WhosWatchingRemoteRules.open(asksPin: true, isLocked: false, canAsk: false) == .refuse)
        #expect(WhosWatchingRemoteRules.open(asksPin: false, isLocked: true, canAsk: false) == .refuse)
    }

    // MARK: - After a failed PIN

    @Test
    func `a wrong PIN asks again while no wrong-PIN wait runs and Who's Watching still shows`() {
        #expect(WhosWatchingRemoteRules.asksAgain(after: .wrongPin, isWaitRunning: false, isStillShowing: true))
    }

    @Test
    func `a wrong-PIN wait, a check that couldn't be made, or leaving Who's Watching ends it with nothing played`() {
        #expect(!WhosWatchingRemoteRules.asksAgain(after: .wrongPin, isWaitRunning: true, isStillShowing: true))
        #expect(!WhosWatchingRemoteRules.asksAgain(after: .wrongPin, isWaitRunning: false, isStillShowing: false))
        #expect(!WhosWatchingRemoteRules.asksAgain(after: .other, isWaitRunning: false, isStillShowing: true))
        // A PIN the server couldn't check, or a profile whose PIN can't be checked now, fails closed rather than
        // asking in a loop.
        #expect(!WhosWatchingRemoteRules.asksAgain(after: .unchecked, isWaitRunning: false, isStillShowing: true))
    }
}
