//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

public enum CastNamespace {
    public static let connection = "urn:x-cast:com.google.cast.tp.connection"
    public static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
    public static let receiver = "urn:x-cast:com.google.cast.receiver"
    public static let media = "urn:x-cast:com.google.cast.media"
}

// MARK: - Sent

/// CONNECT, CLOSE, PING and PONG: a type and nothing else.
struct CastTypeOnly: Encodable {
    var type: String
}

/// The receiver namespace's GET_STATUS, LAUNCH and STOP.
struct CastReceiverRequest: Encodable {
    var type: String
    var requestId: Int
    var appId: String?
    var sessionId: String?
}

/// The media namespace's PLAY, PAUSE, STOP, SEEK, SET_PLAYBACK_RATE and GET_STATUS.
struct CastMediaCommand: Encodable {
    var type: String
    var requestId: Int
    var mediaSessionId: Int?
    var currentTime: Double?
    var playbackRate: Double?
}

struct CastLoadMessage: Encodable {

    struct Media: Encodable {
        var contentId: String
        var contentUrl: String
        var streamType: String
        var contentType: String
        var duration: Double?
        var metadata: Metadata
        var customData: CustomData
    }

    struct Metadata: Encodable {
        /// 1 = MOVIE, 2 = TV_SHOW.
        var metadataType: Int
        var title: String
    }

    struct CustomData: Encodable {
        var playbackID: String
    }

    var type = "LOAD"
    var requestId: Int
    var sessionId: String
    var media: Media
    var autoplay: Bool
    var currentTime: Double?
    var playbackRate: Double
}

// MARK: - Received

struct CastHeader: Decodable {
    var type: String
    var requestId: Int?
}

struct CastReceiverStatusMessage: Decodable {

    struct Status: Decodable {
        var applications: [Application]?
    }

    /// One entry of the receiver's app list. Other apps (an Android TV's idle or native apps) can lack any of these.
    struct Application: Decodable {
        var appId: String?
        var sessionId: String?
        var transportId: String?
    }

    /// A running app we can talk to: it has both ids.
    struct Joined: Equatable {
        var sessionId: String
        var transportId: String
    }

    var status: Status

    /// The Default Media Receiver, if it runs with both ids.
    @MainActor
    var defaultMediaReceiver: Joined? {
        for application in status.applications ?? [] where application.appId == CastSession.defaultMediaReceiverAppID {
            if let sessionId = application.sessionId, let transportId = application.transportId {
                return Joined(sessionId: sessionId, transportId: transportId)
            }
        }
        return nil
    }
}

struct CastMediaStatusMessage: Decodable {

    struct Entry: Decodable {
        var mediaSessionId: Int
        var playerState: String
        var idleReason: String?
        var currentTime: Double?
        var playbackRate: Double?
        var supportedMediaCommands: Int?
        var media: Media?
    }

    struct Media: Decodable {

        var duration: Double?
        var playbackID: String?

        private enum CodingKeys: String, CodingKey {
            case duration
            case customData
        }

        private struct CustomData: Decodable {
            var playbackID: String?
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            duration = try? container.decodeIfPresent(Double.self, forKey: .duration)
            // Another sender's customData can be any shape; it just isn't ours then.
            playbackID = (try? container.decodeIfPresent(CustomData.self, forKey: .customData))??.playbackID
        }
    }

    var status: [Entry]
}
