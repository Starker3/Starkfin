//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit

/// Sessions as the iOS app maps them from Jellyfin's `GET /Sessions` (iOS part 4). Made-up ids only.
enum CompanionFixtures {

    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// What the Apple TV app tells Jellyfin it supports (`Shared/Services/ServerSocketManager.swift`).
    static let appleTVCommands = [
        "DisplayContent", "Play", "PlayMediaSource", "PlayState", "PlayTrailers",
        "SetAudioStreamIndex", "SetMaxStreamingBitrate", "SetSubtitleStreamIndex",
    ]

    /// Part of what Starkfin-other on a Samsung TV supports (litefin `src/api/AuthManager.js`).
    static let samsungCommands = [
        "Mute", "Unmute", "ToggleMute", "SetVolume", "SetAudioStreamIndex", "SetSubtitleStreamIndex", "DisplayContent",
    ]

    /// Severance S1:E2, 50 minutes, English and French audio, English subtitles.
    static let episode = CompanionNowPlaying(
        itemID: "episode-2",
        seriesID: "series-1",
        kind: .episode,
        name: "Half Loop",
        seriesName: "Severance",
        seasonNumber: 1,
        episodeNumber: 2,
        runtimeTicks: 30_000_000_000,
        audioTracks: [TrackStream(index: 1, language: "English"), TrackStream(index: 2, language: "French")],
        subtitleTracks: [TrackStream(index: 3, language: "English")]
    )

    /// Dune (2021), 2 h 35 min, one audio track, no subtitles.
    static let movie = CompanionNowPlaying(
        itemID: "movie-1",
        kind: .movie,
        name: "Dune",
        year: 2021,
        runtimeTicks: 93_000_000_000,
        audioTracks: [TrackStream(index: 1, language: "English")]
    )

    /// The living room Apple TV, signed in to user-1, active 30 seconds ago, unless told otherwise.
    static func session(
        id: String = "session-1",
        deviceID: String = "tvOS_livingroom",
        deviceName: String = "Living Room",
        client: String = "Starkfin tvOS",
        userID: String? = "user-1",
        supportsMediaControl: Bool = true,
        playableMediaTypes: [String] = ["Video"],
        supportedCommands: [String] = appleTVCommands,
        secondsAgo: TimeInterval? = 30,
        lastPlaybackCheckIn: Date? = nil,
        nowPlaying: CompanionNowPlaying? = nil,
        playState: CompanionPlayState = CompanionPlayState()
    ) -> CompanionSession {
        CompanionSession(
            id: id,
            deviceID: deviceID,
            deviceName: deviceName,
            client: client,
            userID: userID,
            supportsMediaControl: supportsMediaControl,
            playableMediaTypes: playableMediaTypes,
            supportedCommands: supportedCommands,
            lastActivity: secondsAgo.map { now.addingTimeInterval(-$0) },
            lastPlaybackCheckIn: lastPlaybackCheckIn,
            nowPlaying: nowPlaying,
            playState: playState
        )
    }
}
