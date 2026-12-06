//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinCast
import Testing

@MainActor
@Suite("Cast media")
struct CastMediaTests {

    let harness = CastSessionHarness()

    var session: CastSession {
        harness.session
    }

    static let playing = #"{"mediaSessionId":3,"playerState":"PLAYING","currentTime":100,"playbackRate":2,"supportedMediaCommands":3,"media":{"duration":3600,"customData":{"playbackID":"p1"}}}"#

    static func loadRequest(isLive: Bool = false) -> CastLoadRequest {
        CastLoadRequest(
            url: URL(string: "http://server.example:8096/videos/abc/master.m3u8?x=1")!,
            title: "Test Movie",
            isEpisode: false,
            isLive: isLive,
            duration: 3600,
            playbackID: "p1",
            autoplay: true,
            startTime: 42,
            playbackRate: 1.5
        )
    }

    @Test
    func `LOAD goes to the receiver app with the stream, title, start, rate and our playbackID`() throws {
        harness.startConnected()
        _ = session.load(Self.loadRequest())

        let load = try #require(harness.transport.sent("LOAD", in: CastNamespace.media).last)
        #expect(load.destination == "web-1")
        #expect(load.json["sessionId"] as? String == CastSessionHarness.appSessionID)
        #expect(load.json["autoplay"] as? Bool == true)
        #expect(load.json["currentTime"] as? Double == 42)
        #expect(load.json["playbackRate"] as? Double == 1.5)

        let media = try #require(load.json["media"] as? [String: Any])
        #expect(media["contentId"] as? String == "http://server.example:8096/videos/abc/master.m3u8?x=1")
        #expect(media["contentType"] as? String == "application/x-mpegURL")
        #expect(media["streamType"] as? String == "BUFFERED")
        #expect(media["duration"] as? Double == 3600)
        #expect((media["metadata"] as? [String: Any])?["metadataType"] as? Int == 1)
        #expect((media["metadata"] as? [String: Any])?["title"] as? String == "Test Movie")
        #expect((media["customData"] as? [String: Any])?["playbackID"] as? String == "p1")
    }

    @Test
    func `A live stream is LIVE, with no duration or start time`() throws {
        harness.startConnected()
        _ = session.load(Self.loadRequest(isLive: true))

        let load = try #require(harness.transport.sent("LOAD", in: CastNamespace.media).last)
        let media = try #require(load.json["media"] as? [String: Any])
        #expect(media["streamType"] as? String == "LIVE")
        #expect(media["duration"] == nil)
        #expect(load.json["currentTime"] == nil)
    }

    @Test
    func `A failed LOAD completes with the receiver's error type`() {
        harness.startConnected()
        let request = session.load(Self.loadRequest())
        harness.transport.deliver(#"{"type":"LOAD_FAILED","requestId":\#(request.id)}"#, namespace: CastNamespace.media, from: "web-1")
        #expect(request.error == .requestFailed("LOAD_FAILED"))
    }

    @Test
    func `LOAD waits 35 seconds for its reply, other commands 10`() {
        harness.startConnected()
        let status = session.requestStatus()
        harness.advance(seconds: 10)
        #expect(status.error == .timedOut)

        let load = session.load(Self.loadRequest())

        harness.advance(seconds: 30)
        #expect(!load.isFinished)

        harness.advance(seconds: 5)
        #expect(load.error == .timedOut)
    }

    @Test
    func `MEDIA_STATUS is passed on, with our playbackID and seek support`() throws {
        harness.startConnected()
        harness.mediaStatus(Self.playing)

        let status = try #require(harness.statuses.last ?? nil)
        #expect(status.mediaSessionID == 3)
        #expect(status.playerState == .playing)
        #expect(status.playbackID == "p1")
        #expect(status.duration == 3600)
        #expect(status.supportsSeek)
        #expect(session.mediaStatus == status)
    }

    @Test
    func `A later status without media keeps the duration and playbackID`() throws {
        harness.startConnected()
        harness.mediaStatus(Self.playing)
        harness.mediaStatus(#"{"mediaSessionId":3,"playerState":"PAUSED","currentTime":150}"#)

        let status = try #require(session.mediaStatus)
        #expect(status.playerState == .paused)
        #expect(status.playbackID == "p1")
        #expect(status.duration == 3600)
    }

    @Test
    func `New media from another sender isn't ours`() throws {
        harness.startConnected()
        harness.mediaStatus(Self.playing)
        harness.mediaStatus(#"{"mediaSessionId":4,"playerState":"PLAYING","media":{"customData":"someone else's"}}"#)

        let status = try #require(session.mediaStatus)
        #expect(status.mediaSessionID == 4)
        #expect(status.playbackID == nil)
    }

    @Test
    func `Status from anything but our receiver app is ignored`() {
        harness.startConnected()
        harness.mediaStatus(Self.playing, from: "web-9")
        #expect(harness.statuses.isEmpty)
    }

    @Test
    func `An empty status list means no media`() {
        harness.startConnected()
        harness.mediaStatus(Self.playing)
        harness.transport.deliver(#"{"type":"MEDIA_STATUS","status":[]}"#, namespace: CastNamespace.media, from: "web-1")
        #expect(session.mediaStatus == nil)
        // Indexed, not `.last`: `.last` of `[CastMediaStatus?]` is a double optional.
        #expect(harness.statuses.count == 2)
        #expect(harness.statuses[1] == nil)
    }

    @Test
    func `While playing, the position runs on at the playback rate, and stops at the end`() {
        harness.startConnected()
        harness.mediaStatus(Self.playing)
        #expect(session.approximateStreamPosition() == 100)

        harness.advance(seconds: 3)
        #expect(session.approximateStreamPosition() == 106)

        harness.mediaStatus(#"{"mediaSessionId":3,"playerState":"PLAYING","currentTime":3599,"playbackRate":1}"#)
        harness.advance(seconds: 5)
        #expect(session.approximateStreamPosition() == 3600)
    }

    @Test
    func `While paused, the position stays where the status put it`() {
        harness.startConnected()
        harness.mediaStatus(#"{"mediaSessionId":3,"playerState":"PAUSED","currentTime":50}"#)
        harness.advance(seconds: 5)
        #expect(session.approximateStreamPosition() == 50)
    }

    @Test
    func `Commands carry the media session id; SEEK carries the target, SET_PLAYBACK_RATE the rate`() {
        harness.startConnected()
        harness.mediaStatus(Self.playing)

        _ = session.pause()
        _ = session.play()
        _ = session.seek(to: 42)
        _ = session.setPlaybackRate(1.25)
        _ = session.stopMedia()

        let sent = harness.transport.sentJSON(CastNamespace.media)
        #expect(sent.compactMap { $0["type"] as? String } == ["PAUSE", "PLAY", "SEEK", "SET_PLAYBACK_RATE", "STOP"])
        #expect(sent.allSatisfy { $0["mediaSessionId"] as? Int == 3 })
        #expect(sent[2]["currentTime"] as? Double == 42)
        #expect(sent[3]["playbackRate"] as? Double == 1.25)
        #expect(harness.transport.sent.filter { $0.namespace == CastNamespace.media }.allSatisfy { $0.destinationID == "web-1" })
    }

    @Test
    func `A command's reply status completes it, after the status is passed on`() {
        harness.startConnected()
        harness.mediaStatus(Self.playing)
        let request = session.pause()

        var statusAtCompletion: CastMediaStatus.PlayerState?
        request.onComplete = { _ in statusAtCompletion = harness.session.mediaStatus?.playerState }
        harness.mediaStatus(#"{"mediaSessionId":3,"playerState":"PAUSED","currentTime":101}"#, requestId: request.id)

        #expect(request.isFinished)
        #expect(request.error == nil)
        #expect(statusAtCompletion == .paused)
    }

    @Test
    func `Play, pause or seek with no media loaded fail at once`() {
        harness.startConnected()
        #expect(session.play().error == .notConnected)
        #expect(session.seek(to: 10).error == .notConnected)
    }
}
