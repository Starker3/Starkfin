//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import Foundation
import JellyfinAPI
import Logging
import StarkfinKit

/// The title as Jellyfin sees it while the slow-line question shows (NER-1028 R6; plan rulings Q7 and Q12): reported as
/// starting, paused at its start, just before the question. Its stop goes out exactly once if nothing plays: the
/// question closed with no answer, the answered stream failed before it played (controller ruling C2), or the player
/// closed or moved on first. Once the player's own start report has gone out, its reports take over. The stop keeps the
/// title's saved resume point (C6), goes out with the sign-in the start went out with (a profile switch can't come
/// between them), and only after the start was answered. A failed report is logged, and the question shows as it does
/// today.
@MainActor
enum StarkfinQualityQuestionReport {

    /// One early report, owned by the player it was made for.
    final class Handle {

        fileprivate let stop: EarlyPlaybackReport
        fileprivate let userSession: UserSession
        fileprivate let playerID: UUID
        fileprivate var ending = EarlyReportEnding()
        fileprivate var started: Task<Void, Never>?
        fileprivate var observation: AnyCancellable?

        fileprivate init(stop: EarlyPlaybackReport, userSession: UserSession, playerID: UUID) {
            self.stop = stop
            self.userSession = userSession
            self.playerID = playerID
        }
    }

    private static let logger = Logger.swiftfin()

    /// The early report each player holds, by `MediaSession.id`. Compared by identity, so an older report's ending never
    /// clears a newer one's.
    private static var open: [UUID: Handle] = [:]

    /// Reports `report` for the player resolving it (`mediaSession`, still loading `report`'s title), then watches that
    /// player until the report ends. `savedPositionTicks` is the title's saved resume point, where the stop reports
    /// (C6). Returns once the start has been answered; `nil` when there is no such player, so nothing was reported.
    static func begin(
        _ report: EarlyPlaybackReport,
        savedPositionTicks: Int?,
        mediaSession: MediaSession?,
        userSession: UserSession
    ) async -> Handle? {
        guard let mediaSession, mediaSession.state == .loadingItem, mediaSession.item.id == report.itemID else {
            logger.warning("No player is loading the title, so it isn't reported before the slow-line question")
            return nil
        }

        let handle = Handle(
            stop: QualityQuestionRules.earlyStop(for: report, savedPositionTicks: savedPositionTicks),
            userSession: userSession,
            playerID: mediaSession.id
        )

        // A report this player still holds (not expected) ends before the new one starts.
        if let previous = open[mediaSession.id] {
            settle(previous, .playerLeft)
        }
        open[mediaSession.id] = handle

        let started = Task { @MainActor in
            await start(report, userSession: userSession)
        }
        handle.started = started

        // The player's state from now on (the publisher sends the current state first). It holds the player weakly: a
        // player that is gone has left.
        handle.observation = mediaSession.core.statePublisher.sink { [weak handle, weak mediaSession] state in
            guard let handle else { return }
            guard let mediaSession else {
                settle(handle, .playerLeft)
                return
            }

            let playerState: EarlyReportPlayerState = switch state {
            case .initial, .loadingItem, .preparing: .starting
            case .playback: .playing
            case .error: .failed
            case .stopped: .stopped
            }

            if let event = QualityQuestionRules.ending(for: playerState, isReportedItem: mediaSession.item.id == report.itemID) {
                settle(handle, event)
            }
        }
        if handle.ending.isSettled {
            handle.observation = nil
        }

        await started.value
        return handle
    }

    /// The question closed with no answer (a remote's Stop, the player closed): the report ends, unless it already has.
    static func unanswered(_ handle: Handle) {
        settle(handle, .unanswered)
    }

    /// The first ending counts; a stop goes out in its own task, after the start, so a cancelled resolve doesn't
    /// cancel it.
    private static func settle(_ handle: Handle, _ event: EarlyReportEnding.Event) {
        let sendsStop = handle.ending.settle(event)

        handle.observation = nil
        if open[handle.playerID] === handle {
            open[handle.playerID] = nil
        }

        guard sendsStop else { return }

        let started = handle.started
        let report = handle.stop
        let userSession = handle.userSession

        Task { @MainActor in
            await started?.value
            await stop(report, userSession: userSession)
        }
    }

    static func start(_ report: EarlyPlaybackReport, userSession: UserSession) async {
        let info = PlaybackStateInfo(
            canSeek: false,
            isPaused: report.isPaused,
            itemID: report.itemID,
            mediaSourceID: report.mediaSourceID,
            positionTicks: report.positionTicks
        )

        do {
            _ = try await userSession.client.send(Paths.reportPlaybackStart(info))
        } catch {
            logger.warning(
                "Couldn't report the title before the slow-line question",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }

    /// At the title's saved resume point, else at the reported start, so the resume point stays as it was (plan ruling
    /// Q12, controller ruling C6). Always with a position: Jellyfin counts a stop without one as watched to the end.
    static func stop(_ report: EarlyPlaybackReport, userSession: UserSession) async {
        let info = PlaybackStopInfo(itemID: report.itemID, mediaSourceID: report.mediaSourceID, positionTicks: report.positionTicks)

        do {
            _ = try await userSession.client.send(Paths.reportPlaybackStopped(info))
        } catch {
            logger.warning(
                "Couldn't report the stop after the slow-line question",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }
}
