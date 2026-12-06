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

@MainActor
struct PlayQueueTests {

    private struct Unplayable: Error {}

    private func itemIDs(_ queue: PlayQueue<String>) -> [String] {
        queue.entries.map(\.itemID)
    }

    /// Plays ids as they are; `seriesNextUp` stands in for the server's next up of a series.
    private func next(
        _ queue: PlayQueue<String>,
        episodeNext: String?,
        continuesEpisodes: Bool = true,
        unplayable: Set<String> = [],
        seriesNextUp: [String: String] = [:],
        skipped: inout [String]
    ) async -> String? {
        var skips: [String] = []
        let result = await queue.next(
            episodeNext: episodeNext,
            continuesEpisodes: continuesEpisodes,
            resolve: { id in
                if unplayable.contains(id) {
                    throw Unplayable()
                }
                return seriesNextUp[id] ?? id
            },
            didSkip: { id, _ in skips.append(id) }
        )
        skipped += skips
        return result
    }

    private func next(_ queue: PlayQueue<String>, episodeNext: String?, continuesEpisodes: Bool = true) async -> String? {
        var skipped: [String] = []
        return await next(queue, episodeNext: episodeNext, continuesEpisodes: continuesEpisodes, skipped: &skipped)
    }

    // MARK: - Adding

    @Test
    func `PlayNext inserts at the head, in the order sent`() {
        let queue = PlayQueue<String>()
        queue.playNext(["a"])
        queue.playNext(["b", "c"])

        #expect(itemIDs(queue) == ["b", "c", "a"])
    }

    @Test
    func `PlayLast appends to the end of the queue, in the order sent`() {
        let queue = PlayQueue<String>()
        queue.playLast(["a", "b"])
        queue.playLast(["c"])

        #expect(itemIDs(queue) == ["a", "b", "c"])
    }

    @Test
    func `PlayNext goes ahead of PlayLast`() {
        let queue = PlayQueue<String>()
        queue.playLast(["last"])
        queue.playNext(["next"])

        #expect(itemIDs(queue) == ["next", "last"])
    }

    @Test
    func `an empty PlayLast adds nothing`() {
        let queue = PlayQueue<String>()
        queue.playLast([])

        #expect(queue.entries.isEmpty)
    }

    @Test
    func `playlist item ids are unique`() {
        let queue = PlayQueue<String>()
        queue.playNext(["a", "a"])
        queue.playLast(["a"])

        let ids = queue.entries.map(\.playlistItemID)
        #expect(Set(ids).count == ids.count)
    }

    // MARK: - Dequeue

    @Test
    func `dequeue falls back to the episode queue when empty`() async {
        let queue = PlayQueue<String>()

        #expect(await next(queue, episodeNext: "S1E2") == "S1E2")
        #expect(await next(queue, episodeNext: nil) == nil)
        #expect(!queue.takesOverAdvance(continuesEpisodes: true))
    }

    @Test
    func `a queued movie interrupts the series, which then carries on`() async {
        // Brief test 1: Bluey S1E1 playing, PlayNext Bambi.
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi"])
        #expect(queue.takesOverAdvance(continuesEpisodes: true))

        #expect(await next(queue, episodeNext: "S1E2") == "Bambi")
        // Bambi has no next episode of its own; the saved one plays.
        #expect(queue.takesOverAdvance(continuesEpisodes: true))
        #expect(await next(queue, episodeNext: nil) == "S1E2")
        #expect(!queue.takesOverAdvance(continuesEpisodes: true))
    }

    @Test
    func `PlayLast plays before the next episode`() async {
        // Owner ruling: the queue always comes before the series carrying on. Bluey S1E1 playing,
        // PlayLast Bambi: Bambi plays next, then S1E2.
        let queue = PlayQueue<String>()
        queue.playLast(["Bambi"])

        #expect(await next(queue, episodeNext: "S1E2") == "Bambi")
        #expect(await next(queue, episodeNext: nil) == "S1E2")
        #expect(await next(queue, episodeNext: nil) == nil)
    }

    @Test
    func `a queued episode carries on through its own series`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["X-S2E5"])

        #expect(await next(queue, episodeNext: "S1E2") == "X-S2E5")
        // X-S2E5's own next episode comes before the saved Bluey one, and replaces it.
        #expect(await next(queue, episodeNext: "X-S2E6") == "X-S2E6")
        #expect(queue.savedContinuation == nil)
    }

    @Test
    func `a series id is resolved at dequeue time, not when queued`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Bluey", "Bluey"])

        var lookups: [String] = []
        var nextUp = "S1E10"
        let resolve: (String) async throws -> String = { id in
            lookups.append(id)
            return id == "Bluey" ? nextUp : id
        }

        #expect(lookups.isEmpty)
        let first = await queue.next(episodeNext: nil, resolve: resolve, didSkip: { _, _ in })
        nextUp = "S1E11"
        let second = await queue.next(episodeNext: nil, resolve: resolve, didSkip: { _, _ in })

        #expect(first == "S1E10")
        #expect(second == "S1E11")
        #expect(lookups == ["Bluey", "Bluey"])
    }

    @Test
    func `forgetting the saved episode once it plays leaves nothing to report`() async {
        // Brief test 4: S1E10 playing, PlayNext Bluey; next up is S1E11, which was going to follow anyway.
        let queue = PlayQueue<String>()
        queue.playNext(["Bluey"])

        var skipped: [String] = []
        let result = await next(queue, episodeNext: "S1E11", seriesNextUp: ["Bluey": "S1E11"], skipped: &skipped)
        #expect(result == "S1E11")
        #expect(queue.savedContinuation == "S1E11")

        queue.forgetSavedContinuation { $0 == result }

        #expect(queue.savedContinuation == nil)
        #expect(queue.reportedQueue(episodeNext: nil, id: { $0 }).isEmpty)
        #expect(!queue.takesOverAdvance(continuesEpisodes: true))
    }

    @Test
    func `an unplayable item is skipped and the queue moves on`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["forbidden", "Bambi"])

        var skipped: [String] = []
        let result = await next(queue, episodeNext: nil, unplayable: ["forbidden"], skipped: &skipped)

        #expect(result == "Bambi")
        #expect(skipped == ["forbidden"])
        #expect(queue.entries.isEmpty)
    }

    @Test
    func `when every queued item is unplayable the episode queue still plays`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["forbidden"])

        var skipped: [String] = []
        let result = await next(queue, episodeNext: "S1E2", unplayable: ["forbidden"], skipped: &skipped)

        #expect(result == "S1E2")
        #expect(skipped == ["forbidden"])
    }

    @Test
    func `PlayLast during a movie plays and then the queue is empty`() async {
        let queue = PlayQueue<String>()
        queue.playLast(["Cars"])

        #expect(await next(queue, episodeNext: nil) == "Cars")
        #expect(await next(queue, episodeNext: nil) == nil)
    }

    @Test
    func `with episode autoplay off queued items play but no episode continues`() async {
        let queue = PlayQueue<String>()
        queue.playLast(["Bambi"])

        #expect(await next(queue, episodeNext: "S1E2", continuesEpisodes: false) == "Bambi")
        #expect(!queue.takesOverAdvance(continuesEpisodes: false))
        #expect(await next(queue, episodeNext: nil, continuesEpisodes: false) == nil)
    }

    // MARK: - Clearing

    @Test
    func `Stop clears the queue and the saved episode`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi", "Cars"])
        _ = await next(queue, episodeNext: "S1E2")
        #expect(queue.savedContinuation == "S1E2")

        queue.clear()

        #expect(queue.entries.isEmpty)
        #expect(queue.savedContinuation == nil)
        #expect(!queue.takesOverAdvance(continuesEpisodes: true))
        #expect(await next(queue, episodeNext: nil) == nil)
    }

    @Test
    func `a lookup that finishes after a clear plays nothing`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi"])

        let result = await queue.next(
            episodeNext: nil,
            resolve: { id in
                queue.clear()
                return id
            },
            didSkip: { _, _ in }
        )

        #expect(result == nil)
    }

    @Test
    func `a cancelled advance leaves the queue as it was`() async {
        // Review S1: the session cancels its advance (a bitrate change, PreviousTrack) mid-lookup.
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi", "Cars"])
        let before = queue.entries

        var skipped: [String] = []
        let task = Task { @MainActor in
            await queue.next(
                episodeNext: "S1E2",
                resolve: { _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw CancellationError()
                },
                didSkip: { id, _ in skipped.append(id) }
            )
        }
        let result = await task.value

        #expect(result == nil)
        #expect(skipped.isEmpty)
        #expect(queue.entries == before)
        #expect(queue.savedContinuation == nil)
    }

    @Test
    func `a lookup that succeeds after its advance was cancelled keeps the entry`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi"])
        let before = queue.entries

        let task = Task { @MainActor in
            await queue.next(
                episodeNext: nil,
                resolve: { id in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return id
                },
                didSkip: { _, _ in }
            )
        }

        #expect(await task.value == nil)
        #expect(queue.entries == before)
    }

    @Test
    func `a PlayNext during a lookup keeps its place at the head`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi", "Cars"])

        let result = await queue.next(
            episodeNext: nil,
            resolve: { id in
                queue.playNext(["Peppa"])
                return id
            },
            didSkip: { _, _ in }
        )

        #expect(result == "Bambi")
        #expect(itemIDs(queue) == ["Peppa", "Cars"])
    }

    // MARK: - Reporting

    @Test
    func `the reported queue is the queued items then the next episode`() {
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi"])

        let reported = queue.reportedQueue(episodeNext: "S1E2", id: { $0 }).map(\.itemID)
        #expect(reported == ["Bambi", "S1E2"])
    }

    @Test
    func `the reported queue follows the order of play with PlayLast`() {
        let queue = PlayQueue<String>()
        queue.playLast(["Bambi"])
        queue.playNext(["Cars"])

        let reported = queue.reportedQueue(episodeNext: "S1E2", id: { $0 }).map(\.itemID)
        #expect(reported == ["Cars", "Bambi", "S1E2"])
    }

    @Test
    func `the reported queue uses the saved episode while a queued movie plays`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Bambi"])
        _ = await next(queue, episodeNext: "S1E2")

        let reported = queue.reportedQueue(episodeNext: nil, id: { $0 })
        #expect(reported.map(\.itemID) == ["S1E2"])
        #expect(reported.map(\.playlistItemID) == [PlayQueue<String>.episodeNextPlaylistItemID])
    }

    @Test
    func `with no next episode only the queued items are reported, and an empty queue reports nothing`() {
        let queue = PlayQueue<String>()
        queue.playLast(["Cars"])

        #expect(queue.reportedQueue(episodeNext: nil, id: { $0 }).map(\.itemID) == ["Cars"])
        #expect(PlayQueue<String>().reportedQueue(episodeNext: nil, id: { $0 }).isEmpty)
    }

    @Test
    func `with episode autoplay off no episode is reported`() {
        // Review N5: the reported queue matches what plays by itself.
        let queue = PlayQueue<String>()
        queue.playLast(["Bambi"])

        let reported = queue.reportedQueue(episodeNext: "S1E2", continuesEpisodes: false, id: { $0 })
        #expect(reported.map(\.itemID) == ["Bambi"])
    }

    // MARK: - A remote PlayNow's list (NER-995)

    @Test
    func `a list plays in its order and then stops, with no episode after it`() async {
        // A shuffle: S1E3 plays, then S1E1 and S1E2 were sent.
        let queue = PlayQueue<String>()
        queue.playList(["S1E1", "S1E2"])

        #expect(await next(queue, episodeNext: "S1E4") == "S1E1")
        #expect(await next(queue, episodeNext: "S1E2") == "S1E2")
        #expect(queue.takesOverAdvance(continuesEpisodes: true))
        #expect(await next(queue, episodeNext: "S1E3") == nil)
        #expect(queue.savedContinuation == nil)
    }

    @Test
    func `a list saves no episode to return to`() async {
        // Review: after a finale, the saved episode would bring back one the list already played.
        let queue = PlayQueue<String>()
        queue.playList(["S1E1"])

        _ = await next(queue, episodeNext: "S1E2")

        #expect(queue.savedContinuation == nil)
        #expect(await next(queue, episodeNext: nil) == nil)
    }

    @Test
    func `a list drops an episode saved before it`() async {
        let queue = PlayQueue<String>()
        queue.playNext(["Cars"])
        _ = await next(queue, episodeNext: "S1E2")
        #expect(queue.savedContinuation == "S1E2")

        queue.playList(["Bambi"])

        #expect(queue.savedContinuation == nil)
        #expect(await next(queue, episodeNext: nil) == "Bambi")
        #expect(await next(queue, episodeNext: nil) == nil)
    }

    @Test
    func `the end of a list is known while its last item plays`() async {
        let queue = PlayQueue<String>()
        #expect(!queue.isAtEndOfList)

        queue.playList(["S1E1"])
        #expect(!queue.isAtEndOfList)

        _ = await next(queue, episodeNext: "S1E5")
        #expect(queue.isAtEndOfList)
        #expect(queue.takesOverAdvance(continuesEpisodes: true))
        #expect(queue.takesOverAdvance(continuesEpisodes: false))
    }

    @Test
    func `a list reports no episode after it`() {
        let queue = PlayQueue<String>()
        queue.playList(["S1E1", "S1E2"])

        #expect(queue.reportedQueue(episodeNext: "S1E5", id: { $0 }).map(\.itemID) == ["S1E1", "S1E2"])
    }

    @Test
    func `the end of a list reports nothing`() async {
        let queue = PlayQueue<String>()
        queue.playList(["S1E1"])
        _ = await next(queue, episodeNext: "S1E5")

        #expect(queue.reportedQueue(episodeNext: "S1E2", id: { $0 }).isEmpty)
    }

    @Test
    func `PlayNext and PlayLast during a list join it, and it still stops at its end`() async {
        let queue = PlayQueue<String>()
        queue.playList(["S1E1"])
        queue.playNext(["Cars"])
        queue.playLast(["Bambi"])

        #expect(itemIDs(queue) == ["Cars", "S1E1", "Bambi"])
        #expect(await next(queue, episodeNext: "S1E2") == "Cars")
        #expect(await next(queue, episodeNext: nil) == "S1E1")
        #expect(await next(queue, episodeNext: "S1E2") == "Bambi")
        #expect(await next(queue, episodeNext: nil) == nil)
    }

    @Test
    func `clearing ends a list, so the episode queue carries on again`() async {
        let queue = PlayQueue<String>()
        queue.playList(["S1E1"])

        queue.clear()

        #expect(!queue.isAtEndOfList)
        #expect(!queue.takesOverAdvance(continuesEpisodes: true))
        #expect(await next(queue, episodeNext: "S1E2") == "S1E2")
    }

    @Test
    func `PlayLast alone still carries on with the series`() async {
        // A single-item PlayNow and PlayNext/PlayLast keep their behaviour.
        let queue = PlayQueue<String>()
        queue.playLast(["Cars"])

        #expect(!queue.isAtEndOfList)
        #expect(await next(queue, episodeNext: "S1E2") == "Cars")
        #expect(await next(queue, episodeNext: nil) == "S1E2")
    }
}

struct PlayQueueExpansionTests {

    /// Two seasons of three episodes.
    private let episodes: [PlayQueueExpansion.Episode] = [
        .init(id: "s1e1", seasonID: "s1"), .init(id: "s1e2", seasonID: "s1"), .init(id: "s1e3", seasonID: "s1"),
        .init(id: "s2e1", seasonID: "s2"), .init(id: "s2e2", seasonID: "s2"), .init(id: "s2e3", seasonID: "s2"),
    ]

    private func collapse(_ ids: [String]) -> (queuedID: String, count: Int) {
        PlayQueueExpansion.collapse(ids[...], seriesID: "series", seriesEpisodes: episodes)
    }

    @Test
    func `every episode of the series is the series`() {
        let result = collapse(episodes.map(\.id))
        #expect(result.queuedID == "series")
        #expect(result.count == 6)
    }

    @Test
    func `every episode of one season is that season`() {
        let result = collapse(["s1e1", "s1e2", "s1e3"])
        #expect(result.queuedID == "s1")
        #expect(result.count == 3)
    }

    @Test
    func `an episode and the rest of the series is that episode`() {
        let result = collapse(["s1e2", "s1e3", "s2e1", "s2e2", "s2e3"])
        #expect(result.queuedID == "s1e2")
        #expect(result.count == 5)
    }

    @Test
    func `a single episode is itself`() {
        let result = collapse(["s2e2"])
        #expect(result.queuedID == "s2e2")
        #expect(result.count == 1)
    }

    @Test
    func `an episode the series list doesn't have is queued on its own`() {
        // The app's episode list and the server's can disagree (specials, virtual episodes).
        let result = PlayQueueExpansion.collapse(["special", "s1e1"][...], seriesID: "series", seriesEpisodes: episodes)
        #expect(result.queuedID == "special")
        #expect(result.count == 1)
    }

    @Test
    func `the run stops at the first item from elsewhere`() {
        let result = PlayQueueExpansion.collapse(
            ["s1e1", "s1e2", "s1e3", "Bambi"][...],
            seriesID: "series",
            seriesEpisodes: episodes
        )
        #expect(result.queuedID == "s1")
        #expect(result.count == 3)
    }
}
