//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The receiver's latest MEDIA_STATUS for the media it's playing.
public struct CastMediaStatus: Equatable, Sendable {

    public enum PlayerState: String, Sendable {
        case idle = "IDLE"
        case playing = "PLAYING"
        case paused = "PAUSED"
        case buffering = "BUFFERING"
        case loading = "LOADING"
    }

    public enum IdleReason: String, Sendable {
        case cancelled = "CANCELLED"
        case interrupted = "INTERRUPTED"
        case finished = "FINISHED"
        case error = "ERROR"
    }

    /// `supportedMediaCommands` bit for SEEK.
    static let seekCommand = 2

    public var mediaSessionID: Int
    public var playerState: PlayerState
    public var idleReason: IdleReason?
    /// Seconds, as of when the status arrived.
    public var currentTime: Double
    public var playbackRate: Double
    public var supportedMediaCommands: Int
    /// Seconds; `nil` for live streams or when the receiver didn't say.
    public var duration: Double?
    /// The `customData.playbackID` the phone sent with LOAD: media this phone loaded has ours.
    public var playbackID: String?

    public var supportsSeek: Bool {
        supportedMediaCommands & Self.seekCommand != 0
    }

    public init(
        mediaSessionID: Int,
        playerState: PlayerState,
        idleReason: IdleReason? = nil,
        currentTime: Double = 0,
        playbackRate: Double = 1,
        supportedMediaCommands: Int = 0,
        duration: Double? = nil,
        playbackID: String? = nil
    ) {
        self.mediaSessionID = mediaSessionID
        self.playerState = playerState
        self.idleReason = idleReason
        self.currentTime = currentTime
        self.playbackRate = playbackRate
        self.supportedMediaCommands = supportedMediaCommands
        self.duration = duration
        self.playbackID = playbackID
    }

    init(_ entry: CastMediaStatusMessage.Entry) {
        self.init(
            mediaSessionID: entry.mediaSessionId,
            // A state this code doesn't know is treated as still getting ready.
            playerState: PlayerState(rawValue: entry.playerState) ?? .buffering,
            idleReason: entry.idleReason.flatMap(IdleReason.init(rawValue:)),
            currentTime: entry.currentTime ?? 0,
            playbackRate: entry.playbackRate ?? 1,
            supportedMediaCommands: entry.supportedMediaCommands ?? 0,
            duration: entry.media?.duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
            playbackID: entry.media?.playbackID
        )
    }
}

/// What to play: an HLS stream URL from Jellyfin and how to start it.
public struct CastLoadRequest: Equatable, Sendable {

    public var url: URL
    public var title: String
    public var isEpisode: Bool
    public var isLive: Bool
    /// Seconds; ignored for live streams.
    public var duration: Double?
    public var playbackID: String
    public var autoplay: Bool
    /// Seconds; ignored for live streams.
    public var startTime: Double?
    public var playbackRate: Double
    public var contentType: String

    public init(
        url: URL,
        title: String,
        isEpisode: Bool,
        isLive: Bool,
        duration: Double?,
        playbackID: String,
        autoplay: Bool,
        startTime: Double?,
        playbackRate: Double,
        contentType: String = "application/x-mpegURL"
    ) {
        self.url = url
        self.title = title
        self.isEpisode = isEpisode
        self.isLive = isLive
        self.duration = duration
        self.playbackID = playbackID
        self.autoplay = autoplay
        self.startTime = startTime
        self.playbackRate = playbackRate
        self.contentType = contentType
    }
}

public extension CastSession {

    func load(_ request: CastLoadRequest) -> CastRequest {
        guard state == .connected, let application else { return .failed(.notConnected) }

        return sendRequest(CastNamespace.media, to: application.transportId, timeout: Self.loadTimeout) { id in
            CastLoadMessage(
                requestId: id,
                sessionId: application.sessionId,
                media: .init(
                    contentId: request.url.absoluteString,
                    contentUrl: request.url.absoluteString,
                    streamType: request.isLive ? "LIVE" : "BUFFERED",
                    contentType: request.contentType,
                    duration: request.isLive ? nil : request.duration,
                    metadata: .init(metadataType: request.isEpisode ? 2 : 1, title: request.title),
                    customData: .init(playbackID: request.playbackID)
                ),
                autoplay: request.autoplay,
                currentTime: request.isLive ? nil : request.startTime,
                playbackRate: request.playbackRate
            )
        }
    }

    func play() -> CastRequest {
        mediaCommand("PLAY")
    }

    func pause() -> CastRequest {
        mediaCommand("PAUSE")
    }

    /// Stops the media; the receiver app keeps running.
    func stopMedia() -> CastRequest {
        mediaCommand("STOP")
    }

    /// To `seconds` from the start; playing or paused stays as it is.
    func seek(to seconds: Double) -> CastRequest {
        mediaCommand("SEEK", currentTime: seconds)
    }

    func setPlaybackRate(_ rate: Double) -> CastRequest {
        mediaCommand("SET_PLAYBACK_RATE", playbackRate: rate)
    }

    /// Asks for a MEDIA_STATUS; it arrives through the media listener before the request completes.
    func requestStatus() -> CastRequest {
        guard state == .connected, let application else { return .failed(.notConnected) }

        return sendRequest(CastNamespace.media, to: application.transportId) {
            CastMediaCommand(type: "GET_STATUS", requestId: $0)
        }
    }

    /// Where playback is now: the last status's position, run on by the time since at its rate while playing, and
    /// never past the end.
    func approximateStreamPosition() -> Double? {
        guard let mediaStatus else { return nil }

        var position = mediaStatus.currentTime
        if mediaStatus.playerState == .playing {
            position += (scheduler.now - statusReceivedAt).castSeconds * mediaStatus.playbackRate
        }
        if let duration = mediaStatus.duration {
            position = min(position, duration)
        }
        return position
    }
}

extension CastSession {

    private func mediaCommand(_ type: String, currentTime: Double? = nil, playbackRate: Double? = nil) -> CastRequest {
        guard state == .connected, let application, let mediaSessionID = mediaStatus?.mediaSessionID else {
            return .failed(.notConnected)
        }

        return sendRequest(CastNamespace.media, to: application.transportId) {
            CastMediaCommand(
                type: type,
                requestId: $0,
                mediaSessionId: mediaSessionID,
                currentTime: currentTime,
                playbackRate: playbackRate
            )
        }
    }

    func handleMedia(_ header: CastHeader, _ data: Data) {
        if header.type == "MEDIA_STATUS", let message = try? JSONDecoder().decode(CastMediaStatusMessage.self, from: data) {
            applyMediaStatus(message.status)
        }

        if let id = header.requestId, let request = takePending(id) {
            request.finish(header.type == "MEDIA_STATUS" ? nil : .requestFailed(header.type))
        }
    }

    /// Later statuses often leave out `media`; keep the duration and playbackID from the same media session.
    private func applyMediaStatus(_ entries: [CastMediaStatusMessage.Entry]) {
        let previous = mediaStatus

        mediaStatus = entries.first.map { entry in
            var status = CastMediaStatus(entry)
            if entry.media == nil, let previous, previous.mediaSessionID == entry.mediaSessionId {
                status.duration = previous.duration
                status.playbackID = previous.playbackID
            }
            return status
        }
        statusReceivedAt = scheduler.now
        mediaListener?.castSession(self, didUpdate: mediaStatus)
    }
}
