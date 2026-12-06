//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/HomesteadClient.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import Get
import JellyfinAPI
import StarkfinKit

/// A refused Homestead call: its status, `X-Homestead-Refusal`, and Homestead's plain-text body, which is a
/// sentence for the user.
struct HomesteadHTTPError: Error, Equatable {

    let status: Int
    let refusal: String?
    let message: String?
}

/// Keeps a refusal's header and body, which Get's default validation drops. It never signs anyone out:
/// the household client has no `StarkfinSessionExpiryDelegate` (household profiles spec 3).
final class HomesteadResponseValidator: APIClientDelegate, Sendable {

    func client(_ client: APIClient, validateResponse response: HTTPURLResponse, data: Data, task: URLSessionTask) throws {
        guard (200 ..< 300).contains(response.statusCode) else {
            let body = String(decoding: data.prefix(500), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)

            throw HomesteadHTTPError(
                status: response.statusCode,
                refusal: response.value(forHTTPHeaderField: HomesteadAPI.refusalHeader),
                message: body.isEmpty ? nil : body
            )
        }
    }
}

/// Homestead's household API (`/plugins/homestead/*`), called with one account's stored sign-in: the **main
/// account's** for every household call (owner rule 2). Raw requests on a `JellyfinClient`, like
/// `SeerrClient`, decoded off the main actor with `HomesteadJSON`.
@MainActor
struct HomesteadClient {

    static let basePath = HomesteadAPI.basePath
    /// The quiet check after a sign-in and on Who's Watching.
    static let listTimeout: TimeInterval = 4
    /// Everything the viewer is waiting for.
    static let actionTimeout: TimeInterval = 15
    /// A household main's own PIN check, which falls back to the PIN on this TV with no answer (fix round 1, M7).
    static let mainPinTimeout: TimeInterval = 5

    let client: JellyfinClient

    init(server: ServerState, accessToken: String) {
        // No network-logging session delegate on purpose: PINs and profile tokens must never reach the
        // on-device log, which every profile can read in Settings.
        self.client = JellyfinClient(
            configuration: .swiftfinConfiguration(url: server.effectiveServerURL, accessToken: accessToken),
            delegate: HomesteadResponseValidator(),
            sessionConfiguration: .swiftfin
        )
    }

    /// `account`'s stored sign-in. `nil` when it isn't on this TV. Reads the keychain directly, since
    /// `UserState.accessToken` asserts when it's missing.
    init?(account: UserState, server: ServerState) {
        guard let token = Container.shared.keychainService().get("\(account.id)-accessToken"), !token.isEmpty else {
            return nil
        }

        self.init(server: server, accessToken: token)
    }

    /// The status of a refused call; `nil` for no answer (a timeout or no network).
    nonisolated static func status(of error: Error) -> Int? {
        (error as? HomesteadHTTPError)?.status
    }

    // MARK: - Reading

    func list() async throws -> [HomesteadProfileRow] {
        try await get("list", timeout: Self.listTimeout)
    }

    func ratings() async throws -> HomesteadRatings {
        try await get("ratings", timeout: Self.actionTimeout)
    }

    func libraries() async throws -> [HomesteadLibrary] {
        try await get("libraries", timeout: Self.actionTimeout)
    }

    // MARK: - Opening and PINs

    func switchTo(profileID: String, pin: String?) async throws -> HomesteadSwitchResult {
        let data = try await post("switch", body: HomesteadPinRequest(profileId: profileID, pin: pin))
        return try await Self.decode(HomesteadSwitchResult.self, from: data)
    }

    /// Returns when the PIN is right; a wrong one throws a 400.
    func verifyPin(profileID: String, pin: String, timeout: TimeInterval = actionTimeout) async throws {
        _ = try await post("verify-pin", body: HomesteadPinRequest(profileId: profileID, pin: pin), timeout: timeout)
    }

    // MARK: - Managing (main account only)

    /// A picture Homestead won't take (a server that only allows its own avatar library) is left out and the rest
    /// sent again: the avatar then shows on this device only (NER-1080). Homestead refuses it before anything else.
    func create(_ fields: HomesteadProfileFields) async throws -> HomesteadCreateResult {
        let data = try await sendingPictureIfTaken(fields) { try await post("create", body: $0) }
        return try await Self.decode(HomesteadCreateResult.self, from: data)
    }

    /// As `create`, for a picture Homestead won't take.
    func update(_ fields: HomesteadProfileFields) async throws {
        _ = try await sendingPictureIfTaken(fields) { try await post("update", body: $0) }
    }

    private func sendingPictureIfTaken(
        _ fields: HomesteadProfileFields,
        send: (HomesteadProfileFields) async throws -> Data
    ) async throws -> Data {
        do {
            return try await send(fields)
        } catch {
            let refused = error as? HomesteadHTTPError
            guard fields.profileImage != nil,
                  HouseholdFormRules.isPictureRefusal(status: refused?.status, message: refused?.message)
            else { throw error }

            var withoutPicture = fields
            withoutPicture.profileImage = nil
            return try await send(withoutPicture)
        }
    }

    func delete(profileID: String, masterPin: String?) async throws {
        _ = try await post("delete", body: HomesteadDeleteRequest(profileId: profileID, masterPin: masterPin))
    }

    // MARK: - Jellyfin

    /// The signed-in user, for a profile's stored `UserDto` after `/switch`.
    func currentUser() async throws -> UserDto {
        try await client.send(Paths.getCurrentUser) { request in
            request.timeoutInterval = Self.actionTimeout
        }.value
    }

    /// Another user, read with the main account's sign-in: a profile's age limit (plan D3).
    func user(id: String) async throws -> UserDto {
        try await client.send(Paths.getUserByID(userID: id)) { request in
            request.timeoutInterval = Self.actionTimeout
        }.value
    }

    /// Ends this sign-in on the server (`POST /Sessions/Logout`).
    func endSession() async throws {
        try await client.send(Paths.reportSessionEnded) { request in
            request.timeoutInterval = Self.actionTimeout
        }
    }

    // MARK: - Requests

    private func get<T: Decodable & Sendable>(_ path: String, timeout: TimeInterval) async throws -> T {
        #if DEBUG
        try StarkfinHouseholdQA.refusal(for: path)
        #endif

        let request = Request<Data>(path: Self.basePath + path)
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = timeout
        }

        return try await Self.decode(T.self, from: response.value)
    }

    private func post(_ path: String, body: some Encodable & Sendable, timeout: TimeInterval = actionTimeout) async throws -> Data {
        #if DEBUG
        try StarkfinHouseholdQA.refusal(for: path)
        #endif

        let request = Request<Data>(path: Self.basePath + path, method: .post, body: body)
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = timeout
        }

        return response.value
    }

    /// Decodes off the main actor.
    private nonisolated static func decode<T: Decodable & Sendable>(_ type: T.Type, from data: Data) async throws -> T {
        try HomesteadJSON.decode(type, from: data)
    }
}
