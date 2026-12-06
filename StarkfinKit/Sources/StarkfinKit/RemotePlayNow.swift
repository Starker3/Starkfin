//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A remote `PlayNow` with several item ids (NER-995). Jellyfin sends a phone's Shuffle as a PlayNow of
/// a shuffled list of episodes, and "play all" from other apps as a PlayNow of the whole list. The item
/// at the start index plays and the ids after it are queued to follow it, in the order sent, in the
/// PlayNext/PlayLast queue (`PlayQueue.playList`). Playback stops at the end of the list.
public enum RemotePlayNow {

    /// The id that plays first and the ids sent after it. A start index outside the list starts at the
    /// first id, as a single-item PlayNow always has. `nil` when there's no id at all.
    public static func split(_ itemIDs: [String], startIndex: Int?) -> (startID: String, following: [String])? {
        guard !itemIDs.isEmpty else { return nil }

        let requested = startIndex ?? 0
        let start = itemIDs.indices.contains(requested) ? requested : 0

        return (itemIDs[start], Array(itemIDs[(start + 1)...]))
    }

    /// What to queue after the start item, as a list that stops at its end (`PlayQueue.playList`).
    /// Jellyfin also sends a plain Play of one episode as that episode and the rest of its series (with
    /// "play next episode automatically" on), and a whole series as its episodes. When the ids after the
    /// start are exactly the episodes that follow it to the end of its series, in order, the episode
    /// queue plays them and stops where the list would, so nothing is queued: a PlayLast still plays
    /// after the current episode, and the server isn't sent the rest of a long series as the queue.
    /// Anything else (a shuffle, a mixed list, a gap, a season with more seasons after it) is queued
    /// exactly as sent.
    ///
    /// - Parameter seriesEpisodeIDs: the playable episodes of the start item's series, in series order;
    ///   empty when the start item isn't an episode.
    public static func queuedAfterStart(
        following: [String],
        startID: String,
        seriesEpisodeIDs: [String]
    ) -> [String] {
        guard !following.isEmpty else { return [] }
        guard let startPosition = seriesEpisodeIDs.firstIndex(of: startID) else { return following }

        let episodesAfterStart = seriesEpisodeIDs[(startPosition + 1)...]

        return episodesAfterStart.elementsEqual(following) ? [] : following
    }
}
