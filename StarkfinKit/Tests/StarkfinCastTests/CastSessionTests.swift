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
@Suite("Cast session")
struct CastSessionTests {

    let harness = CastSessionHarness()

    var session: CastSession {
        harness.session
    }

    // MARK: Starting

    @Test
    func `With no receiver app running, it launches the Default Media Receiver and connects to it`() throws {
        session.start()
        #expect(session.state == .connecting)
        harness.transport.becomeReady()

        let getStatus = try #require(harness.requestID("GET_STATUS", in: CastNamespace.receiver))
        harness.receiverStatus(running: false, requestId: getStatus)

        let launch = try #require(harness.transport.sent("LAUNCH", in: CastNamespace.receiver).last)
        #expect(launch.destination == "receiver-0")
        #expect(launch.json["appId"] as? String == "CC1AD845")
        #expect(harness.events.isEmpty)

        harness.receiverStatus(running: true, requestId: launch.json["requestId"] as? Int)
        #expect(harness.transport.sent("CONNECT", in: CastNamespace.connection).map(\.destination) == ["receiver-0", "web-1"])
        #expect(session.state == .connected)
        #expect(harness.events == ["started"])
    }

    @Test
    func `A receiver app that's already running is joined, not launched again`() {
        harness.startConnected(receiverRunning: true)
        #expect(harness.transport.sent("LAUNCH", in: CastNamespace.receiver).isEmpty)
        #expect(harness.transport.sent("CONNECT", in: CastNamespace.connection).map(\.destination) == ["receiver-0", "web-1"])
        #expect(harness.events == ["started"])
    }

    @Test
    func `A launch error fails the start and closes the connection`() throws {
        session.start()
        harness.transport.becomeReady()
        harness.receiverStatus(running: false, requestId: harness.requestID("GET_STATUS", in: CastNamespace.receiver))
        let launch = try #require(harness.requestID("LAUNCH", in: CastNamespace.receiver))
        harness.transport.deliver(
            #"{"type":"LAUNCH_ERROR","requestId":\#(launch),"reason":"NOT_FOUND"}"#,
            namespace: CastNamespace.receiver
        )

        #expect(harness.events == ["failed(requestFailed(\"LAUNCH_ERROR\"))"])
        #expect(session.state == .ended)
        #expect(harness.transport.isClosed)
    }

    @Test
    func `A Chromecast that can't be reached fails the start`() {
        session.start()
        harness.transport.drop()
        #expect(harness.events == ["failed(connectionFailed)"])
        #expect(session.state == .ended)
    }

    @Test
    func `No answer to GET_STATUS within 10 seconds fails the start`() {
        session.start()
        harness.transport.becomeReady()
        harness.advance(seconds: 9)
        #expect(harness.events.isEmpty)
        harness.advance(seconds: 1)
        #expect(harness.events == ["failed(timedOut)"])
    }

    @Test
    func `LAUNCH waits 30 seconds for the receiver app to start`() {
        session.start()
        harness.transport.becomeReady()
        harness.receiverStatus(running: false, requestId: harness.requestID("GET_STATUS", in: CastNamespace.receiver))
        #expect(harness.requestID("LAUNCH", in: CastNamespace.receiver) != nil)

        harness.advance(seconds: 29)
        #expect(harness.events.isEmpty)
        harness.advance(seconds: 1)
        #expect(harness.events == ["failed(timedOut)"])
    }

    @Test
    func `Other apps in RECEIVER_STATUS, with or without ids, don't stop the start from joining ours`() {
        session.start()
        harness.transport.becomeReady()
        harness.receiverStatus(
            applications: #"""
            {"appId":"E8C28D3C","displayName":"Backdrop"},
            {"appId":"AAAAAAAA","transportId":"other-1"},
            {"appId":"CC1AD845","sessionId":"app-session-1","transportId":"web-1"}
            """#,
            requestId: harness.requestID("GET_STATUS", in: CastNamespace.receiver)
        )

        #expect(harness.transport.sent("LAUNCH", in: CastNamespace.receiver).isEmpty)
        #expect(harness.transport.sent("CONNECT", in: CastNamespace.connection).map(\.destination) == ["receiver-0", "web-1"])
        #expect(harness.events == ["started"])
    }

    @Test
    func `A broadcast with other apps beside ours doesn't end the session`() {
        harness.startConnected()
        harness.receiverStatus(
            applications: #"""
            {"appId":"E8C28D3C","displayName":"Backdrop"},
            {"appId":"AAAAAAAA","sessionId":"other-session"},
            {"appId":"AAAAAAAB","transportId":"other-1"},
            {"appId":"CC1AD845","sessionId":"app-session-1","transportId":"web-1"}
            """#,
            requestId: nil
        )
        #expect(harness.events == ["started"])
        #expect(session.state == .connected)
    }

    // MARK: Requests

    @Test
    func `Each reply is matched to its own request`() {
        harness.startConnected()
        let first = session.requestStatus()
        let second = session.requestStatus()
        #expect(first.id != second.id)

        var completed: [String] = []
        first.onComplete = { completed.append("first \($0.map { "\($0)" } ?? "ok")") }
        second.onComplete = { completed.append("second \($0.map { "\($0)" } ?? "ok")") }

        harness.mediaStatus(#"{"mediaSessionId":1,"playerState":"PLAYING"}"#, requestId: second.id)
        #expect(completed == ["second ok"])
        #expect(!first.isFinished)
    }

    @Test
    func `A request with no reply times out after 10 seconds`() {
        harness.startConnected()
        let request = session.requestStatus()
        var result: CastError??
        request.onComplete = { result = .some($0) }

        harness.advance(seconds: 9)
        #expect(result == nil)
        harness.advance(seconds: 1)
        #expect(result == .some(.timedOut))
        #expect(request.error == .timedOut)
    }

    @Test
    func `A cancelled request never completes, even when its reply comes`() {
        harness.startConnected()
        let request = session.requestStatus()
        var called = false
        request.onComplete = { _ in called = true }
        request.cancel()

        harness.mediaStatus(#"{"mediaSessionId":1,"playerState":"PLAYING"}"#, requestId: request.id)
        harness.advance(seconds: 11)
        #expect(!called)
    }

    @Test
    func `Commands sent before the session connects come back failed at once`() {
        let request = session.requestStatus()
        #expect(request.isFinished)
        #expect(request.error == .notConnected)
    }

    // MARK: Ending

    @Test
    func `Ending stops the receiver app, closes the connection to it, and reports the end`() throws {
        harness.startConnected()
        session.end(stopReceiver: true)

        let stop = try #require(harness.transport.sent("STOP", in: CastNamespace.receiver).last)
        #expect(stop.json["sessionId"] as? String == CastSessionHarness.appSessionID)
        #expect(harness.transport.sent("CLOSE", in: CastNamespace.connection).map(\.destination) == ["web-1"])
        #expect(harness.transport.isClosed)
        #expect(harness.events == ["started", "willEnd", "ended(nil)"])
        #expect(session.state == .ended)
    }

    @Test
    func `Ending without stopping the receiver sends no STOP`() {
        harness.startConnected()
        session.end(stopReceiver: false)
        #expect(harness.transport.sent("STOP", in: CastNamespace.receiver).isEmpty)
        #expect(harness.events == ["started", "willEnd", "ended(nil)"])
    }

    @Test
    func `The receiver app stopping (another phone, or stop on the TV) ends the session`() {
        harness.startConnected()
        harness.receiverStatus(running: false, requestId: nil)
        #expect(harness.events == ["started", "willEnd", "ended(nil)"])
        #expect(session.state == .ended)
    }

    @Test
    func `The receiver app closing our connection ends the session`() {
        harness.startConnected()
        harness.transport.deliver(#"{"type":"CLOSE"}"#, namespace: CastNamespace.connection, from: "web-1")
        #expect(harness.events == ["started", "willEnd", "ended(nil)"])
    }

    // MARK: Reconnecting

    @Test
    func `After 10 seconds of silence it suspends, reconnects a second later, and resumes`() {
        harness.startConnected()
        harness.scheduler.advance(by: .seconds(10))
        #expect(harness.events == ["started", "suspended"])
        #expect(session.state == .suspended)
        #expect(harness.transports.count == 1)

        harness.scheduler.advance(by: .seconds(1))
        #expect(harness.transports.count == 2)
        harness.connect(receiverRunning: true)
        #expect(harness.events == ["started", "suspended", "resumed"])
        #expect(session.state == .connected)
        #expect(harness.transport.sent("CONNECT", in: CastNamespace.connection).map(\.destination) == ["receiver-0", "web-1"])
    }

    @Test
    func `Requests waiting when the connection drops fail with connectionLost`() {
        harness.startConnected()
        let request = session.requestStatus()
        harness.transport.drop()
        #expect(request.error == .connectionLost)
    }

    @Test
    func `A request waiting at a drop fails after the session is reported suspended`() {
        harness.startConnected()
        let request = session.requestStatus()
        request.onComplete = { [harness] _ in harness.record("request failed") }
        harness.transport.drop()
        #expect(harness.events == ["started", "suspended", "request failed"])
    }

    @Test
    func `A request waiting when the app goes to the background fails after the session is reported suspended`() {
        harness.startConnected()
        let request = session.requestStatus()
        request.onComplete = { [harness] _ in harness.record("request failed") }
        session.suspendForBackground()
        #expect(request.error == .connectionLost)
        #expect(harness.events == ["started", "suspended", "request failed"])
    }

    @Test
    func `Ending while suspended reports the end, opens nothing and sends no STOP`() {
        harness.startConnected()
        harness.transport.drop()
        session.end(stopReceiver: true)

        #expect(harness.events == ["started", "suspended", "willEnd", "ended(nil)"])
        #expect(session.state == .ended)
        harness.scheduler.advance(by: .seconds(30))
        #expect(harness.transports.count == 1)
        #expect(harness.transport.sent("STOP", in: CastNamespace.receiver).isEmpty)
    }

    @Test
    func `Reconnecting gives up after 15 seconds: tries at 1, 3, 7 and 11 seconds, then ends`() {
        harness.startConnected()
        harness.newConnectionsFail = true
        harness.transport.drop()
        #expect(harness.events == ["started", "suspended"])

        var triesAt: [Int] = []
        for second in 1 ... 15 {
            let before = harness.transports.count
            harness.scheduler.advance(by: .seconds(1))
            if harness.transports.count > before {
                triesAt.append(second)
            }
        }

        #expect(triesAt == [1, 3, 7, 11])
        #expect(harness.events == ["started", "suspended", "willEnd", "ended(connectionLost)"])
        #expect(session.state == .ended)
    }

    @Test
    func `Back after a drop with the receiver app gone: the session ends as stopped`() {
        harness.startConnected()
        harness.transport.drop()
        harness.scheduler.advance(by: .seconds(1))
        harness.transport.becomeReady()
        harness.receiverStatus(running: false, requestId: harness.requestID("GET_STATUS", in: CastNamespace.receiver))
        #expect(harness.events == ["started", "suspended", "willEnd", "ended(nil)"])
    }

    @Test
    func `A reconnect try that drops after ready, before GET_STATUS answers, is followed by one try at the next step`() {
        harness.startConnected()
        harness.transport.drop()
        harness.scheduler.advance(by: .seconds(1))
        harness.transport.becomeReady()
        harness.transport.drop()

        var triesAt: [Int] = []
        for second in 2 ... 14 {
            let before = harness.transports.count
            harness.scheduler.advance(by: .seconds(1))
            if harness.transports.count > before {
                triesAt.append(second)
            }
        }

        #expect(triesAt == [3])
        for transport in harness.transports.dropLast() {
            #expect(transport.isClosed)
        }
        #expect(harness.events == ["started", "suspended"])
    }

    @Test
    func `A start that drops after ready reports the connection's own error`() {
        session.start()
        harness.transport.becomeReady()
        harness.transport.deliverRaw(Data([0, 0, 0, 2, 0x0B, 0x00]))
        #expect(harness.events == ["failed(protocolError)"])
    }

    @Test
    func `A resumed session outlives the old reconnect deadline`() {
        harness.startConnected()
        harness.scheduler.advance(by: .seconds(10))
        harness.scheduler.advance(by: .seconds(1))
        harness.connect(receiverRunning: true)
        #expect(harness.events == ["started", "suspended", "resumed"])

        harness.advance(seconds: 20)
        #expect(harness.events == ["started", "suspended", "resumed"])
        #expect(session.state == .connected)
    }

    // MARK: Background

    @Test
    func `In the background the connection closes without CLOSE to the app, and nothing reconnects`() {
        harness.startConnected()
        session.suspendForBackground()
        #expect(harness.transport.isClosed)
        #expect(harness.transport.sent("CLOSE", in: CastNamespace.connection).isEmpty)
        #expect(harness.events == ["started", "suspended"])

        harness.scheduler.advance(by: .seconds(60))
        #expect(harness.transports.count == 1)
        #expect(session.state == .suspended)
    }

    @Test
    func `Back in the foreground it reconnects at once and resumes`() {
        harness.startConnected()
        session.suspendForBackground()
        session.resumeFromBackground()
        #expect(harness.transports.count == 2)
        harness.connect(receiverRunning: true)
        #expect(harness.events == ["started", "suspended", "resumed"])
    }
}
