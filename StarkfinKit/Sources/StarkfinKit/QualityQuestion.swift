//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What a TV tells Jellyfin while its slow-line question shows (NER-1028 R6): the title as starting, paused at its start,
/// with the version it will play, so a phone's bar and remote show it with Quality, which answers the question.
public struct EarlyPlaybackReport: Equatable, Sendable {

    public var itemID: String
    public var mediaSourceID: String?
    /// Where the title will start. A Stop before an answer reports this same position (plan ruling Q12), unless the
    /// title has a saved resume point (`QualityQuestionRules.earlyStop`, controller ruling C6).
    public var positionTicks: Int
    public var isPaused: Bool

    public init(itemID: String, mediaSourceID: String?, positionTicks: Int, isPaused: Bool = true) {
        self.itemID = itemID
        self.mediaSourceID = mediaSourceID
        self.positionTicks = positionTicks
        self.isPaused = isPaused
    }
}

/// What a remote's playstate command does while the question shows.
public enum QualityQuestionRemoteAction: Equatable, Sendable {
    /// As today.
    case handle
    /// Nothing plays yet: dropped.
    case ignore
    /// Stop: the question closes with no answer, then the player stops as for any Stop.
    case closeQuestion
}

/// The slow-line question and remotes (NER-1028 R6; plan rulings Q7, Q11 and Q12).
public enum QualityQuestionRules {

    /// Only a start that asks the question reports early (owner, 21 Nov): `nil` for any other decision, or without an
    /// item id. The start is never below 0.
    public static func earlyReport(
        for decision: StartQuality.Decision,
        itemID: String?,
        mediaSourceID: String?,
        startTicks: Int?
    ) -> EarlyPlaybackReport? {
        guard case .ask = decision, let itemID, !itemID.isEmpty else { return nil }

        return EarlyPlaybackReport(
            itemID: itemID,
            mediaSourceID: mediaSourceID.flatMap { $0.isEmpty ? nil : $0 },
            positionTicks: max(0, startTicks ?? 0)
        )
    }

    /// `command` is Jellyfin's `PlaystateCommand` name ("Stop", "Pause"…). Quality (`SetMaxStreamingBitrate`) isn't a
    /// playstate command: it answers the question (`StarkfinRemoteQuality`).
    public static func remoteAction(command: String?, isAsking: Bool) -> QualityQuestionRemoteAction {
        guard isAsking else { return .handle }

        return command == "Stop" ? .closeQuestion : .ignore
    }

    /// What ends `start` when nothing played (controller ruling C6): the same title and version, at the title's saved
    /// resume point when it has one (`userData.playbackPositionTicks`), else where `start` began. So the stop never
    /// clears or moves the resume point, even after "from the beginning" was chosen.
    public static func earlyStop(for start: EarlyPlaybackReport, savedPositionTicks: Int?) -> EarlyPlaybackReport {
        var stop = start

        if let savedPositionTicks, savedPositionTicks > 0 {
            stop.positionTicks = savedPositionTicks
        }

        return stop
    }

    /// How the player's state ends an early report, or `nil` while its stream is still starting. A player that has
    /// moved on to another title has left the reported one, whatever it is doing.
    public static func ending(for state: EarlyReportPlayerState, isReportedItem: Bool) -> EarlyReportEnding.Event? {
        guard isReportedItem else { return .playerLeft }

        switch state {
        case .starting: return nil
        case .playing: return .playerReported
        case .failed: return .streamFailed
        case .stopped: return .playerLeft
        }
    }
}

/// The player that owns an early report, as `QualityQuestionRules.ending` sees it.
public enum EarlyReportPlayerState: Equatable, Sendable {
    /// Its stream is loading or preparing (the question may still be showing).
    case starting
    /// Its stream started and the player sent its own start report.
    case playing
    /// Its stream failed before it played.
    case failed
    /// It closed (Back, a remote's Stop, a profile switch, a new play).
    case stopped
}

/// How one early report ends (NER-1028 R6; controller ruling C2): its stop goes out exactly once, for the first of a
/// question closed with no answer, a stream that failed before it played, or a player that left before playing. Once the
/// player's own start report has gone out, its own reports end the title and the early report never sends a stop.
public struct EarlyReportEnding: Equatable, Sendable {

    public enum Event: Equatable, Sendable {
        /// The question closed with no answer.
        case unanswered
        /// Answered, but the stream failed before it played.
        case streamFailed
        /// The player closed, or moved to another title, before playing.
        case playerLeft
        /// The player's own start report went out: its reports take over.
        case playerReported
    }

    public private(set) var isSettled = false

    public init() {}

    /// Whether the early report's stop goes out now. Only the first event counts.
    public mutating func settle(_ event: Event) -> Bool {
        guard !isSettled else { return false }

        isSettled = true
        return event != .playerReported
    }
}
