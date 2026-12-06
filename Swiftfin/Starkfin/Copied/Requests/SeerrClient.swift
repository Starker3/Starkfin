//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Requests/SeerrClient.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Foundation
import Get
import JellyfinAPI
import Logging
import StarkfinKit
import SwiftUI

/// Calls Seerr through the Jellyfin Enhanced proxy (`/JellyfinEnhanced/jellyseerr/*`) with the signed-in
/// user's Jellyfin client, so every call carries the usual `Authorization: MediaBrowser … Token="…"`
/// header and the plugin maps the Jellyfin user to their Seerr user (spec 5.7).
@MainActor
struct SeerrClient {

    static let basePath = "/JellyfinEnhanced/jellyseerr/"
    /// The availability check runs at launch alongside the libraries. The sidebar doesn't wait for it;
    /// Requests joins within this long, or on a later activation (`StarkfinRootView`).
    static let statusTimeout: TimeInterval = 4
    /// The Requests page's list, card and Discover calls: a hung Seerr shows the page's error and Try
    /// again instead of a spinner for URLSession's default minute (NER-863).
    static let listTimeout: TimeInterval = 10

    let userSession: UserSession

    func userStatus() async throws -> SeerrUserStatus {
        try await get("user-status", timeout: Self.statusTimeout)
    }

    func search(query: String, page: Int = 1) async throws -> SeerrSearchPage {
        try await get("search", query: [("query", query), ("page", String(page))])
    }

    /// The first page of a Discover row. Same shape as a search page.
    func discover(_ row: SeerrDiscoverRow) async throws -> SeerrSearchPage {
        try await get(row.path, query: [("page", "1")], timeout: Self.listTimeout)
    }

    func details(_ mediaType: SeerrMediaType, tmdbID: Int, timeout: TimeInterval? = nil) async throws -> SeerrMediaDetails {
        try await get("\(mediaType.rawValue)/\(tmdbID)", timeout: timeout)
    }

    /// One page of every user's requests, newest first. The proxy forwards only `take`, `skip` and
    /// `filter`, so "My Requests" pages through these (`MyRequestsScan`).
    func requests(take: Int, skip: Int) async throws -> SeerrRequestPage {
        try await get(
            "request",
            query: [("take", String(take)), ("skip", String(skip)), ("filter", "all")],
            timeout: Self.listTimeout
        )
    }

    /// Creates a request. Returns it, or `nil` when the 2xx reply isn't a request object (e.g. a 202
    /// with "No seasons available to request"): then nothing may have been created.
    func request(_ body: SeerrRequestBody) async throws -> SeerrMediaRequest? {
        let request = Request<Data>(path: Self.basePath + "request", method: .post, body: body)
        let data = try await userSession.client.send(request).value

        return try? await Self.decode(SeerrMediaRequest.self, from: data)
    }

    private func get<T: Decodable & Sendable>(
        _ path: String,
        query: [(String, String?)]? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> T {
        let request = Request<Data>(path: Self.basePath + path, query: query)
        let response = try await userSession.client.send(request) { urlRequest in
            if let timeout {
                urlRequest.timeoutInterval = timeout
            }
        }

        return try await Self.decode(T.self, from: response.value)
    }

    /// Decodes off the main actor (the request list can be large).
    private nonisolated static func decode<T: Decodable & Sendable>(_ type: T.Type, from data: Data) async throws -> T {
        try SeerrJSON.decode(type, from: data)
    }
}

/// One availability check (`SeerrConnection.check`). An optional connection alone was lossy: a
/// timeout read as "off" and hid Requests for the whole session.
enum SeerrCheck {

    case on(SeerrConnection)
    case off
    /// No answer yet; the next activation asks again (`StarkfinRootView`).
    case pending

    var connection: SeerrConnection? {
        if case let .on(connection) = self {
            return connection
        }

        return nil
    }
}

/// Seerr for the signed-in user. It exists only when requests are available; otherwise the Requests
/// item and the search row stay hidden (spec 5.1, 6).
struct SeerrConnection {

    private static let logger = Logger.swiftfin()

    let client: SeerrClient
    /// The user's Seerr id, for the "My Requests" filter.
    let userID: Int

    /// Asks the proxy whether requests are on for this user. Never shows an error. A real no is
    /// `.off`: `active: false`, not linked, or a 404 (no plugin). A timeout, no network, a cancelled
    /// request or a server error is `.pending` (`SeerrAvailability`).
    @MainActor
    static func check(userSession: UserSession?) async -> SeerrCheck {
        guard let userSession else { return .off }

        let client = SeerrClient(userSession: userSession)
        let outcome: SeerrCheckOutcome

        do {
            let status = try await client.userStatus()
            outcome = SeerrAvailability.outcome(for: status)
        } catch {
            var statusCode: Int?
            if case let APIError.unacceptableStatusCode(code) = error {
                statusCode = code
            }
            outcome = SeerrAvailability.outcome(failureStatusCode: statusCode)
            logger.info(
                "Seerr requests unavailable",
                metadata: [
                    "error": .string(error.localizedDescription),
                    "outcome": .string(outcome == .off ? "off" : "pending"),
                ]
            )
        }

        switch outcome {
        case let .on(userID):
            return .on(SeerrConnection(client: client, userID: userID))

        case .off:
            logger.info("Seerr requests are off for this user")
            return .off

        case .pending:
            return .pending
        }
    }
}

extension EnvironmentValues {

    /// Set by `StarkfinTabView` when requests are available. Read by the search row.
    @Entry
    var starkfinSeerr: SeerrConnection? = nil

    /// The profile's Max parental rating in Jellyfin, or `nil` for no limit. Set by `StarkfinTabView`.
    @Entry
    var starkfinSeerrAgeLimit: Int? = nil
}

extension Notification.Name {

    /// Posted on the main actor after Seerr accepted a request (`StarkfinRequestDetailViewModel`).
    static let starkfinSeerrRequestSent = Notification.Name("StarkfinSeerrRequestSent")
}

/// A friendly message for a failed request action (spec 6).
struct SeerrActionError: LocalizedError {

    let message: String

    init(_ error: Error) {
        var statusCode: Int?
        if case let APIError.unacceptableStatusCode(code) = error {
            statusCode = code
        }
        self.message = SeerrErrorMessage.request(statusCode: statusCode)
    }

    init(message: String) {
        self.message = message
    }

    var errorDescription: String? {
        message
    }
}
