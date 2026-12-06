//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit
import Testing

struct RemoteTrackHoldTests {

    @Test
    func `a held change is applied once, to the item it was held for`() {
        var hold = RemoteTrackHold()
        hold.hold(audio: 2, for: "item-1")

        #expect(hold.take(for: "item-1") == TrackPicks(audio: 2))
        #expect(hold.take(for: "item-1") == nil)
    }

    @Test
    func `the latest change of each kind wins`() {
        var hold = RemoteTrackHold()
        hold.hold(audio: 2, for: "item-1")
        hold.hold(subtitle: 5, for: "item-1")
        hold.hold(subtitle: -1, for: "item-1")

        #expect(hold.take(for: "item-1") == TrackPicks(audio: 2, subtitle: -1))
    }

    @Test
    func `a change for another item replaces the hold`() {
        var hold = RemoteTrackHold()
        hold.hold(audio: 2, for: "item-1")
        hold.hold(subtitle: 5, for: "item-2")

        #expect(hold.itemID == "item-2")
        #expect(hold.take(for: "item-2") == TrackPicks(subtitle: 5))
    }

    @Test
    func `another item becoming ready drops the hold`() {
        var hold = RemoteTrackHold()
        hold.hold(audio: 2, for: "item-1")

        #expect(hold.take(for: "item-2") == nil)
        #expect(hold.isEmpty)
        #expect(hold.take(for: "item-1") == nil)
    }

    @Test
    func `ids compare without dashes or case`() {
        var hold = RemoteTrackHold()
        hold.hold(audio: 2, for: "AB-CD")

        #expect(hold.take(for: "abcd") == TrackPicks(audio: 2))
    }

    @Test
    func `clearing drops everything`() {
        var hold = RemoteTrackHold()
        hold.hold(audio: 2, subtitle: 3, for: "item-1")
        hold.clear()

        #expect(hold == RemoteTrackHold())
    }

    // MARK: - A Play still being fetched (rule 5, QA item 9)

    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test
    func `a change before the Play's player exists is held for the sent item, and taken when it's ready`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "item-1", now: start)

        let heldAudio = hold.holdForPendingPlay(audio: 2, now: start + 1)
        #expect(heldAudio)
        let heldSubtitle = hold.holdForPendingPlay(subtitle: 4, now: start + 2)
        #expect(heldSubtitle)
        let started = hold.started(itemID: "item-1")
        #expect(started)
        #expect(!hold.isExpecting(now: start + 3))
        #expect(hold.take(for: "item-1") == TrackPicks(audio: 2, subtitle: 4))
    }

    @Test
    func `without a pending Play, nothing is held for one`() {
        var hold = RemoteTrackHold()

        let held = hold.holdForPendingPlay(audio: 2, now: start)
        #expect(!held)
        #expect(hold.isEmpty)
    }

    @Test
    func `a series that starts its next up drops the change: the indexes belong to the sent item`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "series-1", now: start)
        _ = hold.holdForPendingPlay(audio: 2, now: start)

        let started = hold.started(itemID: "series-1")
        #expect(started)
        #expect(hold.take(for: "episode-5") == nil)
        #expect(hold.isEmpty)
    }

    @Test
    func `a dropped Play clears the pending Play and its changes`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "item-1", now: start)
        _ = hold.holdForPendingPlay(audio: 2, subtitle: 3, now: start)

        hold.dropped(itemID: "item-1")

        #expect(hold == RemoteTrackHold())
        let held = hold.holdForPendingPlay(audio: 2, now: start)
        #expect(!held)
    }

    @Test
    func `another item starting or dropping leaves the pending Play alone`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "item-1", now: start)
        _ = hold.holdForPendingPlay(audio: 2, now: start)

        let trailerStarted = hold.started(itemID: "trailer-1")
        #expect(!trailerStarted)
        hold.dropped(itemID: "trailer-1")

        #expect(hold.isExpecting(now: start))
        let started = hold.started(itemID: "item-1")
        #expect(started)
        #expect(hold.take(for: "item-1") == TrackPicks(audio: 2))
    }

    @Test
    func `a new Play replaces the pending one and drops its changes`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "item-1", now: start)
        _ = hold.holdForPendingPlay(audio: 2, now: start)

        hold.expect(itemID: "item-2", now: start + 1)

        #expect(hold.isEmpty)
        #expect(hold.pendingItemID == "item-2")
        let oldStarted = hold.started(itemID: "item-1")
        #expect(!oldStarted)
    }

    @Test
    func `a pending Play stops holding changes after its deadline`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "item-1", now: start)
        let deadline = start + RemoteTrackHold.pendingPlaySeconds

        #expect(hold.isExpecting(now: deadline - 1))
        #expect(!hold.isExpecting(now: deadline))
        let held = hold.holdForPendingPlay(audio: 2, now: deadline + 1)
        #expect(!held)
        #expect(hold.isEmpty)
    }

    @Test
    func `a Play reported late still gets the changes held before its deadline`() {
        var hold = RemoteTrackHold()
        hold.expect(itemID: "item-1", now: start)
        _ = hold.holdForPendingPlay(audio: 2, now: start + 1)

        let started = hold.started(itemID: "ITEM-1")
        #expect(started)
        #expect(hold.take(for: "item1") == TrackPicks(audio: 2))
    }
}
