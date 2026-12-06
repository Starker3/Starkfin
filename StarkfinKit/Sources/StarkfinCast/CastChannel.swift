//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One connection to a Chromecast: frames over a transport, the heartbeat, and virtual connections (CONNECT/CLOSE).
/// Once it reports `.lost`, it's finished; a reconnect makes a new channel.
@MainActor
public final class CastChannel {

    public enum Event {
        case connected
        case message(CastMessage)
        case lost(CastError)
    }

    public static let platformReceiverID = "receiver-0"
    static let heartbeatInterval: Duration = .seconds(5)
    static let silenceLimit: Duration = .seconds(10)

    public var onEvent: ((Event) -> Void)?
    public let senderID: String

    private let transport: CastTransport
    private let scheduler: CastScheduler
    private var decoder = CastFrameDecoder()
    private var heartbeatTimer: CastTimer?
    private var silenceTimer: CastTimer?
    private var isOpen = false
    private var isFinished = false

    public init(transport: CastTransport, scheduler: CastScheduler, senderID: String) {
        self.transport = transport
        self.scheduler = scheduler
        self.senderID = senderID
    }

    public func open() {
        transport.onEvent = { [weak self] event in
            self?.handle(event)
        }
        transport.open()
    }

    public func connect(to destination: String) {
        send(CastTypeOnly(type: "CONNECT"), namespace: CastNamespace.connection, to: destination)
    }

    public func send(_ payload: some Encodable, namespace: String, to destination: String) {
        guard isOpen, !isFinished, let json = try? JSONEncoder().encode(payload) else { return }

        let message = CastMessage(
            sourceID: senderID,
            destinationID: destination,
            namespace: namespace,
            payload: .string(String(decoding: json, as: UTF8.self))
        )
        transport.send(CastFrame.encode(message))
    }

    /// Sends CLOSE to each destination, then closes the connection. No events after this.
    public func close(disconnecting destinations: [String]) {
        guard !isFinished else { return }

        for destination in destinations {
            send(CastTypeOnly(type: "CLOSE"), namespace: CastNamespace.connection, to: destination)
        }
        finish()
    }

    private func handle(_ event: CastTransportEvent) {
        guard !isFinished else { return }

        switch event {
        case .ready:
            isOpen = true
            connect(to: Self.platformReceiverID)
            scheduleHeartbeat()
            resetSilence()
            onEvent?(.connected)

        case let .received(data):
            resetSilence()
            do {
                for message in try decoder.append(data) {
                    handle(message)
                    if isFinished {
                        return
                    }
                }
            } catch {
                lose(.protocolError)
            }

        case let .closed(error):
            lose(error)
        }
    }

    private func handle(_ message: CastMessage) {
        guard message.namespace == CastNamespace.heartbeat else {
            onEvent?(.message(message))
            return
        }

        if case let .string(text) = message.payload,
           let header = try? JSONDecoder().decode(CastHeader.self, from: Data(text.utf8)),
           header.type == "PING"
        {
            send(CastTypeOnly(type: "PONG"), namespace: CastNamespace.heartbeat, to: message.sourceID)
        }
    }

    private func scheduleHeartbeat() {
        heartbeatTimer = scheduler.schedule(after: Self.heartbeatInterval) { [weak self] in
            guard let self, !isFinished else { return }

            send(CastTypeOnly(type: "PING"), namespace: CastNamespace.heartbeat, to: Self.platformReceiverID)
            scheduleHeartbeat()
        }
    }

    private func resetSilence() {
        silenceTimer?.cancel()
        silenceTimer = scheduler.schedule(after: Self.silenceLimit) { [weak self] in
            self?.lose(.connectionLost)
        }
    }

    private func lose(_ error: CastError) {
        guard !isFinished else { return }

        finish()
        onEvent?(.lost(error))
    }

    private func finish() {
        isFinished = true
        heartbeatTimer?.cancel()
        silenceTimer?.cancel()
        transport.onEvent = nil
        transport.close()
    }
}
