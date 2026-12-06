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

@MainActor
extension UserSessionManager {

    /// Plays an item as the signed-in profile, for the server's `PlayNow`/`PlayMediaSource` (Home Assistant
    /// remote control) and for `play` deep links. Upstream's socket `playItem`, plus:
    /// - a series or season plays what its detail page's Play button would (next up, resume, first episode);
    /// - `fallback` is handed the item's page when nothing can be played, so a link lands somewhere.
    ///   `StarkfinTabView` shows it, replacing a player that's up (review N8). An item Jellyfin answers 404 for
    ///   gets a notice instead (NER-946).
    ///
    /// The item is fetched with the profile's token, so a Restricted profile only gets what its Jellyfin
    /// policy allows: anything else fails here (logged) and no player opens. The player is presented
    /// through `routePublisher`, which `StarkfinTabView` presents once, above the sidebar app.
    func starkfinPlay(
        itemID: String,
        mediaSourceID: String? = nil,
        startPositionTicks: Int? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        userSession: UserSession,
        fallback: (@MainActor (NavigationRoute) -> Void)? = nil
    ) {
        Task { @MainActor in
            do {
                let intent = try await userSession.starkfinPlaybackIntent(
                    itemID: itemID,
                    mediaSourceID: mediaSourceID,
                    startPositionTicks: startPositionTicks,
                    audioStreamIndex: audioStreamIndex,
                    subtitleStreamIndex: subtitleStreamIndex
                )

                // A command fetched for a previous login cannot start playback for the new user.
                guard currentSession === userSession else {
                    // Starkfin: a track change held for this Play is dropped with it (track selection spec, rule 5).
                    StarkfinRemoteTrackHold.shared.playDropped(itemID: itemID)
                    return
                }

                starkfinRememberPhonePicks(
                    for: intent,
                    sentItemID: itemID,
                    sentMediaSourceID: mediaSourceID,
                    audio: audioStreamIndex,
                    subtitle: subtitleStreamIndex,
                    userSession: userSession
                )

                let action = PlayMediaAction { [routePublisher] route in
                    routePublisher.send(route)
                }

                action(intent: intent)
                // Starkfin: a track change held for this Play waits for its item (track selection spec, rule 5).
                StarkfinRemoteTrackHold.shared.playStarted(itemID: itemID, session: mediaPlayerManager.currentSession)
            } catch {
                // Starkfin: a track change held for this Play is dropped with it (track selection spec, rule 5).
                StarkfinRemoteTrackHold.shared.playDropped(itemID: itemID)

                logger.error(
                    "Unable to play item remotely",
                    metadata: [
                        "itemID": .string(itemID),
                        "error": .string(error.localizedDescription),
                    ]
                )

                guard let fallback, currentSession === userSession else { return }

                // Jellyfin answers 404 for an item the profile's parental controls hide: say so, rather than
                // open its page, which only showed the raw 404 (NER-946).
                var statusCode: Int?
                if case let APIError.unacceptableStatusCode(code) = error {
                    statusCode = code
                }
                if let notice = PlayLinkNotice.unavailable(statusCode: statusCode, profileName: userSession.user.username) {
                    Notifications[.starkfinPlayLinkUnavailable].post(notice)
                    return
                }

                fallback(.item(id: itemID))
            }
        }
    }
}

@MainActor
extension UserSession {

    /// What `starkfinPlay` plays for an item, fetched with this profile's token: a series or season plays
    /// what its detail page's Play button would (next up, resume, first episode); anything else plays
    /// itself, if it's playable. Also used by the PlayNext/PlayLast queue when an entry is dequeued.
    /// `audioStreamIndex` and `subtitleStreamIndex` are a phone's picks sent with a Play (NER-996): they apply only
    /// when this item itself plays, in the version the phone meant (`StarkfinPhonePlay`), as a pick passed with the
    /// play (track selection spec, rules 1.1, 2.1 and 5). A series' or season's next up plays by the normal rules.
    /// The caller remembers the picks for the show once the play is really starting
    /// (`starkfinRememberPhonePicks`).
    func starkfinPlaybackIntent(
        itemID: String,
        mediaSourceID: String? = nil,
        startPositionTicks: Int? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil
    ) async throws -> PlaybackIntent {
        let entry = try await getFullItem(id: itemID)

        let intent: PlaybackIntent?

        switch entry.snapshot.type {
        case .series, .season:
            let item = entry.snapshot
            intent = try await ItemContentGroupProvider(item: item)
                .starkfinPlaybackIntent(for: item, userSession: self)

        default:
            // `getPlaybackIntent` would hand the player a collection, folder or missing episode
            // (review S3); the Play button's `isPlayable` check is what keeps those out.
            guard entry.snapshot.isPlayable else {
                throw ErrorMessage("Item \(itemID) (\(entry.snapshot.type?.rawValue ?? "no type")) can't be played")
            }

            let mediaSource = entry.value?.mediaSources?.first {
                $0.id == mediaSourceID
            }

            let configuration = with(MediaPlaybackConfiguration()) {
                $0.selectMediaSource(id: mediaSource?.id)
                $0.startSeconds = startPositionTicks.map { .ticks($0) }
                // Starkfin (Apple TV): the phone's tracks, for this item in the version it meant (NER-996, rule 5).
                StarkfinPhonePlay.select(
                    in: &$0,
                    item: entry.snapshot,
                    sentItemID: itemID,
                    sentMediaSourceID: mediaSourceID,
                    audio: audioStreamIndex,
                    subtitle: subtitleStreamIndex
                )
            }

            // Keep the record alive until the playback intent takes ownership
            intent = withExtendedLifetime(entry) {
                entry.snapshot.getPlaybackIntent(
                    userSession: self,
                    configuration: configuration
                )
            }
        }

        guard let intent else { throw ErrorMessage("Nothing to play for item \(itemID)") }

        return intent
    }
}
