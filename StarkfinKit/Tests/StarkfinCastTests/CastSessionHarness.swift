//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import Network
@testable import StarkfinCast

/// A session against a fake Chromecast, with what it told its delegate and media listener.
@MainActor
final class CastSessionHarness: CastSessionDelegate, CastMediaListener {

    static let device = CastDevice(
        id: "tv1",
        name: "Living Room TV",
        model: "Chromecast",
        endpoint: .service(name: "Chromecast-tv1", type: "_googlecast._tcp", domain: "local.", interface: nil)
    )

    static let appSessionID = "app-session-1"
    static let transportID = "web-1"

    let scheduler = ManualScheduler()
    private(set) var transports: [FakeTransport] = []
    private(set) var events: [String] = []
    private(set) var statuses: [CastMediaStatus?] = []
    /// New connections fail at once (a Chromecast that's gone).
    var newConnectionsFail = false
    private(set) var session: CastSession!

    init() {
        session = CastSession(
            device: Self.device,
            makeTransport: { [unowned self] in
                let transport = FakeTransport()
                transport.failsOnOpen = newConnectionsFail
                transports.append(transport)
                return transport
            },
            scheduler: scheduler,
            senderID: "sender-test"
        )
        session.delegate = self
        session.mediaListener = self
    }

    var transport: FakeTransport {
        transports.last!
    }

    // MARK: Driving

    /// Adds a line to `events`, for tests that check the order of things.
    func record(_ event: String) {
        events.append(event)
    }

    /// A RECEIVER_STATUS with the given raw application entries.
    func receiverStatus(applications: String, requestId: Int?) {
        let id = requestId.map { #","requestId":\#($0)"# } ?? ""
        transport.deliver(
            #"{"type":"RECEIVER_STATUS"\#(id),"status":{"applications":[\#(applications)]}}"#,
            namespace: CastNamespace.receiver
        )
    }

    /// The `requestId` of the last message of `type` sent in `namespace` on the current connection.
    func requestID(_ type: String, in namespace: String) -> Int? {
        transport.sent(type, in: namespace).last?.json["requestId"] as? Int
    }

    func receiverStatus(running: Bool, requestId: Int?) {
        let applications = running
            ? #"[{"appId":"CC1AD845","sessionId":"\#(Self.appSessionID)","transportId":"\#(Self.transportID)"}]"#
            : "[]"
        let id = requestId.map { #","requestId":\#($0)"# } ?? ""
        transport.deliver(
            #"{"type":"RECEIVER_STATUS"\#(id),"status":{"applications":\#(applications)}}"#,
            namespace: CastNamespace.receiver
        )
    }

    /// Ready, then answers GET_STATUS (and LAUNCH when nothing runs) so the session joins the receiver app.
    func connect(receiverRunning: Bool = false) {
        transport.becomeReady()
        receiverStatus(running: receiverRunning, requestId: requestID("GET_STATUS", in: CastNamespace.receiver))
        if !receiverRunning {
            receiverStatus(running: true, requestId: requestID("LAUNCH", in: CastNamespace.receiver))
        }
    }

    func startConnected(receiverRunning: Bool = false) {
        session.start()
        connect(receiverRunning: receiverRunning)
    }

    func mediaStatus(_ entry: String, requestId: Int? = nil, from source: String = CastSessionHarness.transportID) {
        let id = requestId.map { #","requestId":\#($0)"# } ?? ""
        transport.deliver(#"{"type":"MEDIA_STATUS"\#(id),"status":[\#(entry)]}"#, namespace: CastNamespace.media, from: source)
    }

    /// Moves time on a second at a time, with the Chromecast's heartbeat arriving each second so the connection stays
    /// alive.
    func advance(seconds: Int) {
        for _ in 0 ..< seconds {
            scheduler.advance(by: .seconds(1))
            if transport.isOpened, !transport.isClosed {
                transport.deliver(#"{"type":"PING"}"#, namespace: CastNamespace.heartbeat)
            }
        }
    }

    // MARK: CastSessionDelegate, CastMediaListener

    func castSessionDidStart(_ session: CastSession) {
        events.append("started")
    }

    func castSession(_ session: CastSession, didFailToStartWith error: CastError) {
        events.append("failed(\(error))")
    }

    func castSessionDidSuspend(_ session: CastSession) {
        events.append("suspended")
    }

    func castSessionDidResume(_ session: CastSession) {
        events.append("resumed")
    }

    func castSessionWillEnd(_ session: CastSession) {
        events.append("willEnd")
    }

    func castSession(_ session: CastSession, didEndWith error: CastError?) {
        events.append("ended(\(error.map { "\($0)" } ?? "nil"))")
    }

    func castSession(_ session: CastSession, didUpdate mediaStatus: CastMediaStatus?) {
        statuses.append(mediaStatus)
    }
}
