//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import Get
import JellyfinAPI
import StarkfinKit

/// Homestead's switch routes as the TV calls them (NER-1026; Homestead 1.0.4), with the signed-in profile's own
/// sign-in: Homestead answers only when this device is the request's TV. Refusals keep their status
/// (`HomesteadResponseValidator`) and never sign anyone out. No network-logging delegate, as `HomesteadClient`.
@MainActor
struct StarkfinTVSwitchClient {

    static let timeout: TimeInterval = 8

    private let client: JellyfinClient

    init(userSession: UserSession) {
        self.client = JellyfinClient(
            configuration: .swiftfinConfiguration(
                url: userSession.server.effectiveServerURL,
                accessToken: userSession.user.accessToken
            ),
            delegate: HomesteadResponseValidator(),
            sessionConfiguration: .swiftfin
        )
    }

    /// `GET remote/switch/{id}`: `404` when it isn't this TV's, or it has expired.
    func status(requestID: String) async throws -> TVSwitchStatus {
        let request = Request<Data>(path: TVSwitchAPI.statusPath(requestID: requestID))
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.timeout
        }

        return try HomesteadJSON.decode(TVSwitchStatus.self, from: response.value)
    }

    /// `POST remote/switch/{id}/state`.
    func report(_ state: TVSwitchState, requestID: String) async throws {
        let request = Request<Data>(
            path: TVSwitchAPI.statePath(requestID: requestID),
            method: .post,
            body: TVSwitchStateBody(state: state)
        )
        _ = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.timeout
        }
    }

    /// `POST remote/switch/{id}/redeem`: returns on a `2xx` only; the TV skips its prompt only then.
    func redeem(requestID: String) async throws {
        let request = Request<Data>(path: TVSwitchAPI.redeemPath(requestID: requestID), method: .post)
        _ = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.timeout
        }
    }

    // MARK: - A held play on Who's Watching (NER-1035; Homestead 1.0.5)

    /// `POST remote/held-play`: a phone's play waits on Who's Watching for `pinKind`, for the signed-in profile. `404`
    /// from a Homestead before 1.0.5.
    func openHeldPlay(pinKind: HeldPlayPinKind) async throws -> TVSwitchTicket {
        let request = Request<Data>(path: HeldPlayAPI.openPath, method: .post, body: HeldPlayRequestBody(pinKind: pinKind))
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.timeout
        }

        return try HomesteadJSON.decode(TVSwitchTicket.self, from: response.value)
    }

    /// `POST remote/switch/{id}/redeem` for a held play: the status of a `2xx` answer (`HeldPlayTVRules.redeemed` takes
    /// only a `204`); a refusal throws.
    func redeemHeldPlay(requestID: String) async throws -> Int? {
        let request = Request<Data>(path: TVSwitchAPI.redeemPath(requestID: requestID), method: .post)
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.timeout
        }

        return response.statusCode
    }
}
