//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The wait before reconnecting the Jellyfin socket after its session ended: 2 s, doubling to 60 s,
/// back to 2 s once a connection succeeds. Keeps remote control alive without hammering a server
/// that is restarting.
public struct SocketBackoff: Equatable, Sendable {

    public static let initialDelay: Duration = .seconds(2)
    public static let maximumDelay: Duration = .seconds(60)

    /// What `next()` returns.
    public private(set) var upcomingDelay: Duration = initialDelay

    public init() {}

    /// The delay to wait now. The one after it doubles, up to `maximumDelay`.
    public mutating func next() -> Duration {
        let delay = upcomingDelay
        upcomingDelay = min(delay * 2, Self.maximumDelay)
        return delay
    }

    /// After a successful connection.
    public mutating func reset() {
        upcomingDelay = Self.initialDelay
    }
}

/// What the socket does once its session has ended.
public enum SocketReconnectPolicy {

    public enum Action: Equatable, Sendable {

        /// A reconnect was asked for (server connection changed, app came to the foreground): go now.
        case reconnectNow

        /// The connection was lost: wait out the backoff, then reconnect.
        case reconnectAfterBackoff

        /// Wait until something asks for a reconnect.
        case waitForSignal
    }

    /// - Parameters:
    ///   - isExplicitReconnect: The session was ended to reconnect.
    ///   - wasRefused: The server rejected the credentials, or there was no token (`SocketEnd.isRefusal`).
    ///     Retrying would only repeat that, so wait for the server connection to change, the app to come
    ///     back to the foreground (one retry each time, review N3) or the user to sign in again.
    ///   - isSignedIn: A profile is signed in. That alone keeps the socket up, so the server can route
    ///     remote-control commands to it, as do admin subscriptions (`hasClaims`).
    ///   - hasClaims: Something has subscribed to socket updates (sessions, activity log, tasks).
    public static func action(
        isExplicitReconnect: Bool,
        wasRefused: Bool,
        isSignedIn: Bool,
        hasClaims: Bool
    ) -> Action {
        if isExplicitReconnect {
            return .reconnectNow
        }

        if wasRefused {
            return .waitForSignal
        }

        return isSignedIn || hasClaims ? .reconnectAfterBackoff : .waitForSignal
    }
}

/// How a socket session's event stream ended.
public enum SocketEnd: Equatable, Sendable {

    /// The server answered 401/403.
    case unauthorized

    /// There was no token to connect with.
    case missingAccessToken

    /// Anything else: an explicit disconnect, or the SDK giving up on a lost connection.
    case dropped

    /// Retrying would only repeat it, as the SDK's own `isFatal` says (review N2), so the socket waits for
    /// a signal (`SocketReconnectPolicy`) rather than back off and retry.
    public var isRefusal: Bool {
        self != .dropped
    }
}
