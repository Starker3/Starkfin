//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import Network

public enum CastError: Error, Equatable, Sendable {
    /// The connection couldn't be opened, or the network closed it.
    case connectionFailed
    /// Nothing heard from the Chromecast for `CastChannel.silenceLimit`, or a reconnect ran out of time.
    case connectionLost
    /// The Chromecast sent bytes that aren't Cast messages.
    case protocolError
    /// No reply in time: `CastSession.requestTimeout`, or the longer `loadTimeout` for LOAD and `launchTimeout` for LAUNCH.
    case timedOut
    /// The Chromecast answered with an error message; the value is its `type` (`LOAD_FAILED`, `LAUNCH_ERROR`, …).
    case requestFailed(String)
    /// The Default Media Receiver didn't start.
    case launchFailed
    /// A command was sent while the session wasn't connected, or before any media was loaded.
    case notConnected
}

public enum CastTransportEvent: Sendable {
    case ready
    case received(Data)
    case closed(CastError)
}

/// The byte pipe to one Chromecast. `NetworkCastTransport` in the app; a fake in tests.
@MainActor
public protocol CastTransport: AnyObject {

    var onEvent: ((CastTransportEvent) -> Void)? { get set }

    func open()
    func send(_ data: Data)
    /// Sends what is queued, then closes. No events after this.
    func close()
}

/// TLS to the Chromecast's port 8009 (the Bonjour service's port), on the main queue.
@MainActor
public final class NetworkCastTransport: CastTransport {

    public var onEvent: ((CastTransportEvent) -> Void)?

    private let endpoint: NWEndpoint
    private var connection: NWConnection?
    private var isReady = false

    public init(endpoint: NWEndpoint) {
        self.endpoint = endpoint
    }

    public func open() {
        guard connection == nil else { return }

        let tls = NWProtocolTLS.Options()
        // Chromecasts present a self-signed device certificate. The endpoint is always a device Bonjour found on this
        // network, and we skip the optional device-authentication step (spec, "Out of scope").
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, complete in complete(true) }, .main)

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10

        let connection = NWConnection(to: endpoint, using: NWParameters(tls: tls, tcp: tcp))
        self.connection = connection
        isReady = false

        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                self?.handle(state, of: connection)
            }
        }
        connection.start(queue: .main)

        // tcp.connectionTimeout covers only TCP; a stalled TLS handshake would otherwise sit in .preparing forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.connection === connection, !self.isReady else { return }

                self.finish(.connectionFailed)
            }
        }
    }

    public func send(_ data: Data) {
        guard let connection else { return }

        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard error != nil else { return }

            MainActor.assumeIsolated {
                guard let self, self.connection === connection else { return }

                self.finish(.connectionFailed)
            }
        })
    }

    public func close() {
        guard let connection else { return }

        self.connection = nil
        onEvent = nil

        // Before .ready a final-message send may never complete (.preparing, .waiting), so cancel directly.
        guard isReady else {
            connection.cancel()
            return
        }

        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
        // In case the completion never comes; cancelling twice is harmless.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            connection.cancel()
        }
    }

    private func handle(_ state: NWConnection.State, of connection: NWConnection) {
        guard connection === self.connection else { return }

        switch state {
        case .ready:
            isReady = true
            onEvent?(.ready)

            // The ready handler may have closed the transport.
            guard connection === self.connection else { return }

            receive(on: connection)

        case .failed, .waiting:
            finish(.connectionFailed)

        default:
            break
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, self.connection === connection else { return }

                if let data, !data.isEmpty {
                    self.onEvent?(.received(data))
                }

                // The handler may have closed the connection.
                guard self.connection === connection else { return }

                if error != nil || isComplete {
                    self.finish(.connectionFailed)
                } else {
                    self.receive(on: connection)
                }
            }
        }
    }

    private func finish(_ error: CastError) {
        let connection = connection
        self.connection = nil
        connection?.cancel()

        let onEvent = onEvent
        self.onEvent = nil
        onEvent?(.closed(error))
    }
}
