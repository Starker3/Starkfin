//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Store/StarkfinUserDataComparison.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit

/// Decides whether a fetch changed an item's user data (`ItemRecord.merge`).
///
/// Jellyfin 12.3 returns a different `Key` for the same episode from `/Items/{id}` than from the list
/// endpoints (Next Up, Episodes, Resume), and other fields can differ too between endpoints. Counting those
/// made each fetch report a change, so a series page rebuilt itself and Home's Continue Watching and Next Up
/// refreshed again after every sign-in (NER-799, NER-795). Only the fields that can move an item in a row
/// count (`HomeRowRefreshRules`, `RowUserData`): played, position, play count, last played, favourite and
/// likes. Other code still reads the full stored user data.
///
/// The comparison of the JellyfinAPI type stays here; the field list is StarkfinKit's.
enum StarkfinUserDataComparison {

    static func isSame(_ lhs: UserItemDataDto?, _ rhs: UserItemDataDto?) -> Bool {
        !HomeRowRefreshRules.changesRows(lhs.map(rowData), rhs.map(rowData))
    }

    private static func rowData(_ data: UserItemDataDto) -> RowUserData {
        RowUserData(
            isPlayed: data.isPlayed,
            playbackPositionTicks: data.playbackPositionTicks,
            playCount: data.playCount,
            lastPlayedDate: data.lastPlayedDate,
            isFavorite: data.isFavorite,
            likes: data.isLikes
        )
    }
}
