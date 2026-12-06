//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One Jellyfin session as plain values, for the TV companion's rules (iOS part 4 spec §3). The app maps Jellyfin's
/// `SessionInfoDto` to it; StarkfinKit has no JellyfinAPI.
public struct CompanionSession: Equatable, Sendable, Identifiable {

    /// Jellyfin's session id. It changes when the TV app restarts; `deviceID` doesn't.
    public var id: String
    public var deviceID: String
    /// The name Jellyfin shows for the device ("Living Room"); a name set on the server's Devices page wins.
    public var deviceName: String
    /// Jellyfin's client name: "Starkfin tvOS", "Starkfin Tizen", "Jellyfin Web"…
    public var client: String
    public var userID: String?
    public var supportsMediaControl: Bool
    /// "Video", "Audio"…
    public var playableMediaTypes: [String]
    /// Jellyfin's general command names: "SetVolume", "SetAudioStreamIndex"…
    public var supportedCommands: [String]
    public var lastActivity: Date?
    /// When the TV last reported its playback position.
    public var lastPlaybackCheckIn: Date?
    public var nowPlaying: CompanionNowPlaying?
    public var playState: CompanionPlayState
    /// The bitrate the server sends the video at while it transcodes it (Jellyfin's `TranscodingInfo`); `nil` while
    /// the video plays as it is. Session-level, so a held remote tap doesn't freeze it (NER-1028).
    public var videoTranscodeBitrate: Int?

    public init(
        id: String,
        deviceID: String,
        deviceName: String,
        client: String,
        userID: String?,
        supportsMediaControl: Bool,
        playableMediaTypes: [String],
        supportedCommands: [String] = [],
        lastActivity: Date?,
        lastPlaybackCheckIn: Date? = nil,
        nowPlaying: CompanionNowPlaying? = nil,
        playState: CompanionPlayState = CompanionPlayState(),
        videoTranscodeBitrate: Int? = nil
    ) {
        self.id = id
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.client = client
        self.userID = userID
        self.supportsMediaControl = supportsMediaControl
        self.playableMediaTypes = playableMediaTypes
        self.supportedCommands = supportedCommands
        self.lastActivity = lastActivity
        self.lastPlaybackCheckIn = lastPlaybackCheckIn
        self.nowPlaying = nowPlaying
        self.playState = playState
        self.videoTranscodeBitrate = videoTranscodeBitrate
    }
}

/// What a TV is playing: the title, and the playing version's tracks (Jellyfin fills the now-playing item's streams
/// from the version that plays).
public struct CompanionNowPlaying: Equatable, Sendable {

    public var itemID: String
    /// An episode's series, for its poster.
    public var seriesID: String?
    public var kind: HeroMetadata.Kind
    public var name: String?
    public var seriesName: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var year: Int?
    public var runtimeTicks: Int?
    public var audioTracks: [TrackStream]
    public var subtitleTracks: [TrackStream]
    /// Live TV: no Quality row (NER-1028, plan ruling Q4).
    public var isLive: Bool

    public init(
        itemID: String,
        seriesID: String? = nil,
        kind: HeroMetadata.Kind,
        name: String? = nil,
        seriesName: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        year: Int? = nil,
        runtimeTicks: Int? = nil,
        audioTracks: [TrackStream] = [],
        subtitleTracks: [TrackStream] = [],
        isLive: Bool = false
    ) {
        self.itemID = itemID
        self.seriesID = seriesID
        self.kind = kind
        self.name = name
        self.seriesName = seriesName
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.year = year
        self.runtimeTicks = runtimeTicks
        self.audioTracks = audioTracks
        self.subtitleTracks = subtitleTracks
        self.isLive = isLive
    }
}

/// The TV's player, as it last reported it.
public struct CompanionPlayState: Equatable, Sendable {

    public var positionTicks: Int?
    public var isPaused: Bool
    public var audioStreamIndex: Int?
    /// -1 when subtitles are off.
    public var subtitleStreamIndex: Int?
    /// 0–100; only TVs that take `SetVolume` report it.
    public var volumeLevel: Int?
    public var isMuted: Bool

    public init(
        positionTicks: Int? = nil,
        isPaused: Bool = false,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        volumeLevel: Int? = nil,
        isMuted: Bool = false
    ) {
        self.positionTicks = positionTicks
        self.isPaused = isPaused
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
        self.volumeLevel = volumeLevel
        self.isMuted = isMuted
    }
}
