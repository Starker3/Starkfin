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

/// Homestead's household remote (`/plugins/homestead/remote/...`, Homestead 1.0.3; iOS part 4 step B): the TVs of the
/// household's profiles, and Play and remote commands relayed to them. Called with the signed-in profile's own
/// sign-in, as Jellyfin's calls are; Homestead answers only a household's main account (plan ruling B1). Refusals
/// keep their status and `X-Homestead-Refusal` (`HomesteadResponseValidator`) and never sign anyone out.
@MainActor
final class StarkfinHouseholdRemoteClient {

    /// The list is read about once a second while something shows; a slow answer is a failed read. Ten seconds, so a
    /// slow connection away from home answers where Jellyfin's own read would (step B final review).
    static let readTimeout: TimeInterval = 10
    static let commandTimeout: TimeInterval = 8

    private static let sessionsPath = HomesteadAPI.basePath + "remote/sessions"

    private let userSession: UserSession
    private var cachedClient: JellyfinClient?

    init(userSession: UserSession) {
        self.userSession = userSession
    }

    /// Rebuilt when the server's address changes (local or remote), as `UserSession.client` is. No network-logging
    /// delegate, as `HomesteadClient`.
    private var client: JellyfinClient {
        let url = userSession.server.effectiveServerURL

        if let cachedClient, cachedClient.configuration.url == url {
            return cachedClient
        }

        let client = JellyfinClient(
            configuration: .swiftfinConfiguration(url: url, accessToken: userSession.user.accessToken),
            delegate: HomesteadResponseValidator(),
            sessionConfiguration: .swiftfin
        )
        cachedClient = client

        return client
    }

    /// The household's TVs, as plain values (the same mapping as Jellyfin's own list).
    func sessions() async throws -> [CompanionSession] {
        try Self.qaRefusal("remote/sessions")

        let request = Request<[SessionInfoDto]>(
            path: Self.sessionsPath,
            query: [("activeWithinSeconds", String(CompanionTargets.activeWithinSeconds))]
        )
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.readTimeout
        }

        return response.value.compactMap(CompanionSession.init(session:))
    }

    func play(_ request: CompanionPlayRequest, sessionID: String) async throws {
        try await post("play", sessionID: sessionID, body: RemotePlayBody(request))
    }

    func playstate(_ command: PlaystateCommand, sessionID: String, seekPositionTicks: Int?) async throws {
        try await post(
            "playstate",
            sessionID: sessionID,
            body: RemotePlaystateBody(command: command.rawValue, seekPositionTicks: seekPositionTicks)
        )
    }

    /// Track, volume and mute commands.
    func general(_ name: GeneralCommandType, arguments: [String: String]?, sessionID: String) async throws {
        try await post("command", sessionID: sessionID, body: RemoteCommandBody(name: name.rawValue, arguments: arguments ?? [:]))
    }

    private func post(_ action: String, sessionID: String, body: some Encodable & Sendable) async throws {
        try Self.qaRefusal("remote/" + action)

        let id = sessionID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? sessionID
        let request = Request<Data>(path: Self.sessionsPath + "/" + id + "/" + action, method: .post, body: body)
        _ = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.commandTimeout
        }
    }

    // MARK: - The TV profile switch (Homestead 1.0.4; NER-1026)

    /// Read once a second while the switch sheet waits; a slow answer is a failed read, which changes nothing.
    static let switchReadTimeout: TimeInterval = 4

    /// `POST remote/sessions/{id}/switch`: asks the TV to switch to `profileID`, this phone's own profile.
    func requestSwitch(sessionID: String, profileID: String) async throws -> TVSwitchTicket {
        try Self.qaRefusal("remote/switch")

        let request = Request<Data>(
            path: TVSwitchAPI.requestPath(sessionID: sessionID),
            method: .post,
            body: TVSwitchRequestBody(profileID: profileID)
        )
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.commandTimeout
        }

        return try HomesteadJSON.decode(TVSwitchTicket.self, from: response.value)
    }

    /// `GET remote/switch/{id}`: the request as Homestead holds it; `404` once it has expired.
    func switchStatus(requestID: String) async throws -> TVSwitchStatus {
        try Self.qaRefusal("remote/switch")

        let request = Request<Data>(path: TVSwitchAPI.statusPath(requestID: requestID))
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.switchReadTimeout
        }

        return try HomesteadJSON.decode(TVSwitchStatus.self, from: response.value)
    }

    /// `POST remote/switch/{id}/pin`: the household PIN typed on the phone, or for a held play the household PIN or the
    /// profile's own PIN (NER-1035). Never logged.
    func sendSwitchPin(_ pin: String, requestID: String) async throws {
        try Self.qaRefusal("remote/switch")

        let request = Request<Data>(path: TVSwitchAPI.pinPath(requestID: requestID), method: .post, body: TVSwitchPinBody(pin: pin))
        _ = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.commandTimeout
        }
    }

    // MARK: - A play held on Who's Watching (Homestead 1.0.5; NER-1035)

    /// `GET remote/sessions/{id}/held-play`: the TV session's held play while it waits for a PIN; `404` otherwise, or
    /// before Homestead 1.0.5. Its PIN goes with `sendSwitchPin`, as the switch's.
    func heldPlay(sessionID: String) async throws -> HeldPlayStatus {
        try Self.qaRefusal("remote/held-play")

        return try await readHeldPlay(path: HeldPlayAPI.sessionPath(sessionID: sessionID))
    }

    /// `GET remote/switch/{id}` for a held play, which Homestead answers with the held-play view (`RequestId`, `State`,
    /// `ProfileId`, `ProfileName`, `PinKind`, `ExpiresAt`), not the switch's; `404` once it has gone.
    func heldPlayStatus(requestID: String) async throws -> HeldPlayStatus {
        try Self.qaRefusal("remote/switch")

        return try await readHeldPlay(path: TVSwitchAPI.statusPath(requestID: requestID))
    }

    private func readHeldPlay(path: String) async throws -> HeldPlayStatus {
        let request = Request<Data>(path: path)
        let response = try await client.send(request) { urlRequest in
            urlRequest.timeoutInterval = Self.switchReadTimeout
        }

        return try HomesteadJSON.decode(HeldPlayStatus.self, from: response.value)
    }

    /// QA only: `-StarkfinQAHomesteadMissing YES` answers 404 here too, as a server without Homestead 1.0.3 does.
    private static func qaRefusal(_ path: String) throws {
        #if DEBUG
        try StarkfinHouseholdQA.refusal(for: path)
        #endif
    }
}

/// `POST …/play`: what Jellyfin's own Play takes. Homestead reads its bodies in any case.
private struct RemotePlayBody: Encodable, Sendable {

    let itemIds: [String]
    let playCommand: String
    let startPositionTicks: Int?
    let mediaSourceId: String?
    let audioStreamIndex: Int?
    let subtitleStreamIndex: Int?

    init(_ request: CompanionPlayRequest) {
        self.itemIds = request.itemIDs
        self.playCommand = request.command.rawValue
        self.startPositionTicks = request.startPositionTicks
        self.mediaSourceId = request.mediaSourceID
        self.audioStreamIndex = request.audioStreamIndex
        self.subtitleStreamIndex = request.subtitleStreamIndex
    }
}

/// `POST …/playstate`.
private struct RemotePlaystateBody: Encodable, Sendable {

    let command: String
    let seekPositionTicks: Int?
}

/// `POST …/command`.
private struct RemoteCommandBody: Encodable, Sendable {

    let name: String
    let arguments: [String: String]
}
