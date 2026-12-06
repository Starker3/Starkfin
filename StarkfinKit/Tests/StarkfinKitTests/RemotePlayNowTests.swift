//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct RemotePlayNowTests {

    // MARK: - split

    @Test
    func `the start item plays and the ids after it follow, in the order sent`() {
        let split = RemotePlayNow.split(["e3", "e1", "e4", "e2"], startIndex: nil)

        #expect(split?.startID == "e3")
        #expect(split?.following == ["e1", "e4", "e2"])
    }

    @Test
    func `a start index skips the ids before it`() {
        let split = RemotePlayNow.split(["a", "b", "c", "d"], startIndex: 2)

        #expect(split?.startID == "c")
        #expect(split?.following == ["d"])
    }

    @Test
    func `a start index past the end starts at the first id, as before`() {
        let split = RemotePlayNow.split(["a", "b"], startIndex: 5)

        #expect(split?.startID == "a")
        #expect(split?.following == ["b"])
    }

    @Test
    func `a negative start index starts at the first id`() {
        let split = RemotePlayNow.split(["a", "b"], startIndex: -1)

        #expect(split?.startID == "a")
        #expect(split?.following == ["b"])
    }

    @Test
    func `one id has nothing to follow it`() {
        let split = RemotePlayNow.split(["a"], startIndex: 0)

        #expect(split?.startID == "a")
        #expect(split?.following == [])
    }

    @Test
    func `the last id as the start has nothing to follow it`() {
        let split = RemotePlayNow.split(["a", "b", "c"], startIndex: 2)

        #expect(split?.startID == "c")
        #expect(split?.following == [])
    }

    @Test
    func `no ids is nothing to play`() {
        #expect(RemotePlayNow.split([], startIndex: 0) == nil)
    }

    // MARK: - queuedAfterStart

    private let series = ["s1e1", "s1e2", "s1e3", "s2e1", "s2e2"]

    @Test
    func `an episode and the rest of its series in order queues nothing: the episode queue plays them anyway`() {
        // Jellyfin's PlayNow of one episode, with "play next episode automatically" on.
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e3", "s2e1", "s2e2"],
            startID: "s1e2",
            seriesEpisodeIDs: series
        )

        #expect(queued == [])
    }

    @Test
    func `a whole series in order queues nothing after its first episode`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e2", "s1e3", "s2e1", "s2e2"],
            startID: "s1e1",
            seriesEpisodeIDs: series
        )

        #expect(queued == [])
    }

    @Test
    func `a season in order with more seasons after it is queued, so playback stops at its end`() {
        // Review: a list stops at its end, where the episode queue would carry on into season 2.
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e2", "s1e3"],
            startID: "s1e1",
            seriesEpisodeIDs: series
        )

        #expect(queued == ["s1e2", "s1e3"])
    }

    @Test
    func `the last season in order queues nothing: the series ends where it does`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s2e2"],
            startID: "s2e1",
            seriesEpisodeIDs: series
        )

        #expect(queued == [])
    }

    @Test
    func `a shuffled series is queued exactly as sent`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e1", "s2e2", "s1e3", "s2e1"],
            startID: "s1e2",
            seriesEpisodeIDs: series
        )

        #expect(queued == ["s1e1", "s2e2", "s1e3", "s2e1"])
    }

    @Test
    func `a shuffle starting with the first episode, with the rest out of order, is queued as sent`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s2e2", "s1e2", "s2e1", "s1e3"],
            startID: "s1e1",
            seriesEpisodeIDs: series
        )

        #expect(queued == ["s2e2", "s1e2", "s2e1", "s1e3"])
    }

    @Test
    func `in-order episodes with something else after them are all queued, so nothing jumps ahead`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e2", "movie"],
            startID: "s1e1",
            seriesEpisodeIDs: series
        )

        #expect(queued == ["s1e2", "movie"])
    }

    @Test
    func `an episode that skips one is queued as sent`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e3"],
            startID: "s1e1",
            seriesEpisodeIDs: series
        )

        #expect(queued == ["s1e3"])
    }

    @Test
    func `a start that isn't an episode of a known series queues everything as sent`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["movie2", "movie3"],
            startID: "movie1",
            seriesEpisodeIDs: []
        )

        #expect(queued == ["movie2", "movie3"])
    }

    @Test
    func `a start missing from its series' episodes queues everything as sent`() {
        let queued = RemotePlayNow.queuedAfterStart(
            following: ["s1e2"],
            startID: "elsewhere",
            seriesEpisodeIDs: series
        )

        #expect(queued == ["s1e2"])
    }

    @Test
    func `nothing following queues nothing`() {
        let queued = RemotePlayNow.queuedAfterStart(following: [], startID: "s1e1", seriesEpisodeIDs: series)

        #expect(queued == [])
    }
}
