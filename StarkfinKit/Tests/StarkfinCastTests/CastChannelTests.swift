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
@Suite("Cast connection")
struct CastChannelTests {

    let scheduler = ManualScheduler()
    let transport = FakeTransport()
    let channel: CastChannel
    let log = Log()

    final class Log {
        var events: [String] = []
        var messages: [CastMessage] = []
    }

    init() {
        channel = CastChannel(transport: transport, scheduler: scheduler, senderID: "sender-test")
        let log = log
        channel.onEvent = { event in
            switch event {
            case .connected:
                log.events.append("connected")
            case let .message(message):
                log.messages.append(message)
            case let .lost(error):
                log.events.append("lost(\(error))")
            }
        }
    }

    func openAndReady() {
        channel.open()
        transport.becomeReady()
    }

    @Test
    func `Nothing is sent until the connection is ready; then CONNECT goes to receiver-0`() {
        channel.open()
        #expect(transport.isOpened)
        #expect(transport.sent.isEmpty)
        #expect(log.events.isEmpty)

        transport.becomeReady()
        let connects = transport.sent("CONNECT", in: CastNamespace.connection)
        #expect(connects.map(\.destination) == ["receiver-0"])
        #expect(transport.sent.first?.sourceID == "sender-test")
        #expect(log.events == ["connected"])
    }

    @Test
    func `The Chromecast's PING is answered with PONG and not passed on`() {
        openAndReady()
        transport.deliver(#"{"type":"PING"}"#, namespace: CastNamespace.heartbeat)
        #expect(transport.sent("PONG", in: CastNamespace.heartbeat).map(\.destination) == ["receiver-0"])
        #expect(log.messages.isEmpty)
    }

    @Test
    func `A PING goes out every 5 seconds`() {
        openAndReady()
        scheduler.advance(by: .seconds(4))
        #expect(transport.sent("PING", in: CastNamespace.heartbeat).isEmpty)
        scheduler.advance(by: .seconds(1))
        transport.deliver(#"{"type":"PONG"}"#, namespace: CastNamespace.heartbeat)
        scheduler.advance(by: .seconds(5))
        #expect(transport.sent("PING", in: CastNamespace.heartbeat).count == 2)
    }

    @Test
    func `10 seconds of silence is a lost connection, and the transport is closed`() {
        openAndReady()
        scheduler.advance(by: .seconds(9))
        #expect(log.events == ["connected"])
        scheduler.advance(by: .seconds(1))
        #expect(log.events == ["connected", "lost(connectionLost)"])
        #expect(transport.isClosed)
    }

    @Test
    func `Any message within 10 seconds keeps the connection alive`() {
        openAndReady()
        scheduler.advance(by: .seconds(9))
        transport.deliver(#"{"type":"PONG"}"#, namespace: CastNamespace.heartbeat)
        scheduler.advance(by: .seconds(9))
        #expect(log.events == ["connected"])
    }

    @Test
    func `Other namespaces' messages are passed on`() {
        openAndReady()
        transport.deliver(#"{"type":"MEDIA_STATUS","status":[]}"#, namespace: CastNamespace.media, from: "web-1")
        #expect(log.messages.map(\.sourceID) == ["web-1"])
    }

    @Test
    func `Bytes that aren't Cast messages lose the connection`() {
        openAndReady()
        transport.deliverRaw(Data([0, 0, 0, 2, 0x0B, 0x00]))
        #expect(log.events == ["connected", "lost(protocolError)"])
        #expect(transport.isClosed)
    }

    @Test
    func `The network closing the connection is reported once`() {
        openAndReady()
        transport.drop()
        #expect(log.events == ["connected", "lost(connectionFailed)"])
        scheduler.advance(by: .seconds(30))
        #expect(log.events == ["connected", "lost(connectionFailed)"])
    }

    @Test
    func `A failure before ready is reported as lost`() {
        channel.open()
        transport.drop()
        #expect(log.events == ["lost(connectionFailed)"])
    }

    @Test
    func `Closing sends CLOSE to each destination, closes the transport, and reports nothing more`() {
        openAndReady()
        channel.close(disconnecting: ["web-1"])
        #expect(transport.sent("CLOSE", in: CastNamespace.connection).map(\.destination) == ["web-1"])
        #expect(transport.isClosed)
        scheduler.advance(by: .seconds(30))
        #expect(log.events == ["connected"])
        #expect(transport.sent("PING", in: CastNamespace.heartbeat).isEmpty)
    }
}
