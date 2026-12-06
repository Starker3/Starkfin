//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One entry in the PlayNext/PlayLast queue.
public struct PlayQueueEntry: Equatable, Sendable {

    /// An item id as the command sent it: a movie, an episode, a series or a season. It's only looked
    /// up when it's dequeued, so a series plays whatever is next up at that moment.
    public let itemID: String

    /// Unique within the queue; reported to the server as `PlaylistItemId`.
    public let playlistItemID: String
}

/// Starkfin's explicit play queue, which sits in front of the episode queue (the next episode of what's
/// playing). `Next` is whatever the player plays: a playback intent in the app, a plain value in tests.
///
/// Order of play when the current item ends (or on any "next"):
/// 1. the queued entries, head first: PlayNext inserts at the head, PlayLast appends. The queue always
///    comes before the series carrying on (owner ruling, 2026-10-29);
/// 2. then the next episode of what's playing;
/// 3. then the episode saved when the first queued item took over from a series, so a movie queued
///    during Bluey S1E1 plays and then S1E2 does.
///
/// A remote PlayNow's list (`playList`, NER-995) changes the end: when its entries run out, playback stops,
/// as Jellyfin web does, rather than the series carrying on (controller ruling, review of NER-995).
@MainActor
public final class PlayQueue<Next> {

    public private(set) var entries: [PlayQueueEntry] = []

    /// The next episode of the series that was playing when a queued item took over from it.
    public private(set) var savedContinuation: Next?

    /// Set by `playList`: when the entries run out, nothing plays next. Cleared by `clear()`.
    public private(set) var endsAfterEntries = false

    /// Bumped by `clear()`, so a lookup that finishes after a Stop doesn't play anything.
    private var generation = 0
    private var lastPlaylistItemID = 0

    public init() {}

    public var hasEntries: Bool {
        !entries.isEmpty
    }

    /// The last item of a PlayNow's list is playing: there's nothing next, not even an episode.
    public var isAtEndOfList: Bool {
        endsAfterEntries && !hasEntries
    }

    /// Several ids keep their order, ahead of everything already queued.
    public func playNext(_ itemIDs: [String]) {
        entries.insert(contentsOf: itemIDs.map(makeEntry), at: 0)
    }

    /// Several ids keep their order, after everything already queued but before the next episode.
    public func playLast(_ itemIDs: [String]) {
        entries.append(contentsOf: itemIDs.map(makeEntry))
    }

    /// A remote PlayNow's ids after its first item (NER-995): appended like PlayLast, and playback stops
    /// once they've played. No episode is saved to return to, and one saved earlier is dropped: it could
    /// bring back an episode the list already played.
    public func playList(_ itemIDs: [String]) {
        entries.append(contentsOf: itemIDs.map(makeEntry))
        savedContinuation = nil
        endsAfterEntries = true
    }

    public func clear() {
        entries.removeAll()
        savedContinuation = nil
        endsAfterEntries = false
        generation += 1
    }

    /// Drops the saved episode when it's what plays now: a queued series that resolves to the episode
    /// that was going to follow anyway.
    public func forgetSavedContinuation(where isPlaying: (Next) -> Bool) {
        if let savedContinuation, isPlaying(savedContinuation) {
            self.savedContinuation = nil
        }
    }

    /// Whether `next` should decide what plays, rather than the episode queue on its own: there's
    /// something queued, a PlayNow's list that stops at its end, or a saved episode to return to (only
    /// when episodes continue).
    public func takesOverAdvance(continuesEpisodes: Bool) -> Bool {
        hasEntries || endsAfterEntries || (continuesEpisodes && savedContinuation != nil)
    }

    /// Takes what plays next off the queue.
    ///
    /// - Parameters:
    ///   - episodeNext: the next episode of what's playing now, if any.
    ///   - continuesEpisodes: `false` when episode autoplay is off and the item ended by itself: queued
    ///     items still play, but no episode is continued.
    ///   - resolve: looks a queued id up, at dequeue time. A throw skips the entry (`didSkip`).
    /// - Returns: `nil` when nothing is left (always, once a PlayNow's list has played: no episode
    ///   follows it), when the queue was cleared during a lookup, or when the
    ///   calling task was cancelled. A cancelled advance leaves the queue as it was (review S1): the
    ///   session cancels it when something else replaces the item, and that's no reason to drop entries.
    public func next(
        episodeNext: Next?,
        continuesEpisodes: Bool = true,
        resolve: (String) async throws -> Next,
        didSkip: (String, any Error) -> Void
    ) async -> Next? {
        let episodeNext = continuesEpisodes && !endsAfterEntries ? episodeNext : nil

        while let entry = entries.first {
            // The entry stays queued until its lookup is done; a PlayNext during the lookup can put items
            // in front of it, so it's removed by its playlist item id.
            let generation = generation
            let result: Result<Next, any Error>

            do {
                result = try await .success(resolve(entry.itemID))
            } catch {
                result = .failure(error)
            }

            guard generation == self.generation, !Task.isCancelled else { return nil }

            if case let .failure(error) = result, Self.isCancellation(error) {
                return nil
            }

            entries.removeAll { $0.playlistItemID == entry.playlistItemID }

            if let episodeNext {
                savedContinuation = episodeNext
            }

            switch result {
            case let .success(next):
                return next
            case let .failure(error):
                didSkip(entry.itemID, error)
            }
        }

        guard !endsAfterEntries else { return nil }

        let next = episodeNext ?? (continuesEpisodes ? savedContinuation : nil)
        if continuesEpisodes {
            savedContinuation = nil
        }
        return next
    }

    /// What will play, in order, as (item id, playlist item id) for the server's `NowPlayingQueue`:
    /// the entries, then the next episode. Series and seasons are reported by their own id.
    ///
    /// With `continuesEpisodes` off (episode autoplay off), or for a PlayNow's list, no episode is
    /// reported, since none plays by itself. The next episode after a queued *episode* is that episode's own next one, which isn't known
    /// until it plays, so until then the saved episode is reported in its place.
    public func reportedQueue(
        episodeNext: Next?,
        continuesEpisodes: Bool = true,
        id: (Next) -> String?
    ) -> [(itemID: String, playlistItemID: String)] {
        let continuationID = continuesEpisodes && !endsAfterEntries ? (episodeNext ?? savedContinuation).flatMap(id) : nil
        var queue = entries.map { (itemID: $0.itemID, playlistItemID: $0.playlistItemID) }

        if let continuationID {
            queue.append((continuationID, Self.episodeNextPlaylistItemID))
        }

        return queue
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    /// The playlist item id reported for the next episode when it isn't a queued entry.
    public static var episodeNextPlaylistItemID: String {
        "starkfin-next-episode"
    }

    private func makeEntry(_ itemID: String) -> PlayQueueEntry {
        lastPlaylistItemID += 1
        return PlayQueueEntry(itemID: itemID, playlistItemID: "starkfin-\(lastPlaylistItemID)")
    }
}

/// Jellyfin expands a play command before sending it to the client: a series or season becomes all of
/// its episodes, and a single episode becomes that episode and the rest of its series (when the user has
/// "play next episode automatically" on). Starkfin queues what was asked for instead, so "play Bluey
/// next" queues one entry, the series, rather than every episode from S1E1.
public enum PlayQueueExpansion {

    public struct Episode: Equatable, Sendable {

        public let id: String
        public let seasonID: String?

        public init(id: String, seasonID: String?) {
            self.id = id
            self.seasonID = seasonID
        }
    }

    /// `ids` starts with an episode of the series whose playable episodes are `seriesEpisodes`. Returns
    /// how many of `ids` belong to it (the run of that series' episodes at the front) and the one id
    /// to queue for them:
    /// - every episode of the series: the series;
    /// - every episode of one season, and nothing else: that season;
    /// - otherwise (one episode, or an episode and the rest of the series): the first episode. The
    ///   episode queue carries on through the series after it anyway.
    ///
    /// The first episode of a series on its own arrives exactly as the whole series does, so it's
    /// queued as the series; likewise the first episode of the last season as that season.
    public static func collapse(
        _ ids: ArraySlice<String>,
        seriesID: String,
        seriesEpisodes: [Episode]
    ) -> (queuedID: String, count: Int) {
        guard let first = ids.first else { return (seriesID, 0) }

        let seriesIDs = Set(seriesEpisodes.map(\.id))
        let run = ids.prefix { seriesIDs.contains($0) }

        guard run.count > 1 else { return (first, 1) }

        let runIDs = Set(run)

        if runIDs.isSuperset(of: seriesIDs) {
            return (seriesID, run.count)
        }

        if let seasonID = seriesEpisodes.first(where: { $0.id == first })?.seasonID {
            let seasonIDs = Set(seriesEpisodes.filter { $0.seasonID == seasonID }.map(\.id))

            if runIDs == seasonIDs {
                return (seasonID, run.count)
            }
        }

        return (first, run.count)
    }
}
