//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import JellyfinAPI
import StarkfinKit

/// Jellyfin's standard remote-control calls for the TV companion (iOS part 4 spec §3): `GET /Sessions`
/// (`controllableByUserId`, `activeWithinSeconds`), `POST /Sessions/{id}/Playing`, `POST /Sessions/{id}/Playing/{command}`
/// and `POST /Sessions/{id}/Command`. Every call carries the signed-in profile's token, so the server allows only
/// what that profile may do. Step B: `household` is Homestead's household remote beside them, and the `route:`
/// variants pick one per TV (`CompanionHouseholdRules.route`).
@MainActor
struct StarkfinCompanionClient {

    let userSession: UserSession
    /// Homestead's household remote, for the TVs of the household's other profiles (step B).
    let household: StarkfinHouseholdRemoteClient

    init(userSession: UserSession) {
        self.userSession = userSession
        self.household = StarkfinHouseholdRemoteClient(userSession: userSession)
    }

    /// This device, which the TV list leaves out.
    var deviceID: String {
        userSession.client.configuration.deviceID
    }

    /// The sessions this profile can control that were active in the last 12 hours, as plain values
    /// (`CompanionTargets.activeWithinSeconds`).
    func sessions() async throws -> [CompanionSession] {
        let parameters = Paths.GetSessionsParameters(
            controllableByUserID: userSession.user.id,
            activeWithinSeconds: CompanionTargets.activeWithinSeconds
        )
        let response = try await userSession.client.send(Paths.getSessions(parameters: parameters))

        return response.value.compactMap(CompanionSession.init(session:))
    }

    func play(_ request: CompanionPlayRequest, sessionID: String) async throws {
        let parameters = Paths.PlayParameters(
            playCommand: request.command == .playShuffle ? .playShuffle : .playNow,
            itemIDs: request.itemIDs,
            startPositionTicks: request.startPositionTicks,
            mediaSourceID: request.mediaSourceID,
            audioStreamIndex: request.audioStreamIndex,
            subtitleStreamIndex: request.subtitleStreamIndex
        )

        _ = try await userSession.client.send(Paths.play(sessionID: sessionID, parameters: parameters))
    }

    func playstate(_ command: PlaystateCommand, sessionID: String, seekPositionTicks: Int? = nil) async throws {
        let request = Paths.sendPlaystateCommand(
            sessionID: sessionID,
            command: command.rawValue,
            seekPositionTicks: seekPositionTicks,
            controllingUserID: userSession.user.id
        )

        _ = try await userSession.client.send(request)
    }

    /// Track, volume and mute commands.
    func general(_ name: GeneralCommandType, arguments: [String: String]? = nil, sessionID: String) async throws {
        let command = GeneralCommand(arguments: arguments, controllingUserID: userSession.user.id, name: name)

        _ = try await userSession.client.send(Paths.sendFullGeneralCommand(sessionID: sessionID, command))
    }

    // MARK: - Step B: one route per TV

    func play(_ request: CompanionPlayRequest, sessionID: String, route: CompanionRoute) async throws {
        switch route {
        case .jellyfin:
            try await play(request, sessionID: sessionID)
        case .homestead:
            try await household.play(request, sessionID: sessionID)
        }
    }

    func playstate(
        _ command: PlaystateCommand,
        sessionID: String,
        seekPositionTicks: Int? = nil,
        route: CompanionRoute
    ) async throws {
        switch route {
        case .jellyfin:
            try await playstate(command, sessionID: sessionID, seekPositionTicks: seekPositionTicks)
        case .homestead:
            try await household.playstate(command, sessionID: sessionID, seekPositionTicks: seekPositionTicks)
        }
    }

    func general(
        _ name: GeneralCommandType,
        arguments: [String: String]? = nil,
        sessionID: String,
        route: CompanionRoute
    ) async throws {
        switch route {
        case .jellyfin:
            try await general(name, arguments: arguments, sessionID: sessionID)
        case .homestead:
            try await household.general(name, arguments: arguments, sessionID: sessionID)
        }
    }
}

extension CompanionSession {

    /// Plain values for StarkfinKit's rules (StarkfinKit has no JellyfinAPI). `nil` without a session or device id.
    init?(session: SessionInfoDto) {
        guard let id = session.id, let deviceID = session.deviceID else { return nil }

        let playState = session.playState

        self.init(
            id: id,
            deviceID: deviceID,
            deviceName: session.deviceName ?? "",
            client: session.client ?? "",
            userID: session.userID,
            supportsMediaControl: session.isSupportsMediaControl == true,
            playableMediaTypes: session.playableMediaTypes?.map(\.rawValue) ?? [],
            supportedCommands: session.supportedCommands?.map(\.rawValue) ?? [],
            lastActivity: session.lastActivityDate,
            lastPlaybackCheckIn: session.lastPlaybackCheckIn,
            nowPlaying: session.nowPlayingItem.flatMap(CompanionNowPlaying.init(item:)),
            playState: CompanionPlayState(
                positionTicks: playState?.positionTicks,
                isPaused: playState?.isPaused == true,
                audioStreamIndex: playState?.audioStreamIndex,
                subtitleStreamIndex: playState?.subtitleStreamIndex,
                volumeLevel: playState?.volumeLevel,
                isMuted: playState?.isMuted == true
            ),
            // Only a video transcode says which step the TV plays at (NER-1028, plan ruling Q3).
            videoTranscodeBitrate: session.transcodingInfo.flatMap { $0.isVideoDirect == false ? $0.bitrate : nil }
        )
    }
}

extension CompanionNowPlaying {

    /// The now-playing item, with the playing version's tracks (Jellyfin fills `mediaStreams` from it).
    init?(item: BaseItemDto) {
        guard let itemID = item.id else { return nil }

        let streams = item.mediaStreams ?? []

        self.init(
            itemID: itemID,
            seriesID: item.seriesID,
            kind: HeroMetadata(item: item).kind,
            name: item.name,
            seriesName: item.seriesName,
            seasonNumber: item.parentIndexNumber,
            episodeNumber: item.indexNumber,
            year: item.productionYear,
            runtimeTicks: item.runTimeTicks,
            audioTracks: streams.filter { $0.type == .audio }.compactMap(TrackStream.init(stream:)),
            subtitleTracks: streams.filter { $0.type == .subtitle }.compactMap(TrackStream.init(stream:)),
            // Live TV has no Quality row (NER-1028, plan ruling Q4).
            isLive: item.isLive == true || [.tvChannel, .liveTvChannel, .liveTvProgram, .program].contains(item.type)
        )
    }
}
