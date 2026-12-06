//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import Foundation
import JellyfinAPI

// Video quality (NER-793). The rules live in StarkfinKit (`PlaybackQuality.swift`); this file maps them
// onto upstream's bitrate and resolution limits, the profile's storage and the player session.

extension QualityChoices: @retroactive Defaults.Serializable {}
extension QualityChoices: Storable {}

extension StoredValues.Keys.User {

    /// The profile's remembered quality choices, per movie file or TV season.
    static func starkfinQualityChoices(id: String) -> StoredValues.Key<QualityChoices> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinQualityChoices", default: QualityChoices())
    }
}

extension QualityOption {

    /// Upstream's bitrate limit for this step: the matching setting, or "Maximum" for Original.
    var playbackBitrate: PlaybackBitrate {
        maxBitrate.flatMap(PlaybackBitrate.init(rawValue:)) ?? .max
    }

    /// Upstream's resolution limit for this step, or none for Original.
    var playbackResolution: PlaybackResolution {
        maxHeight.flatMap(PlaybackResolution.init(rawValue:)) ?? .max
    }
}

@MainActor
enum StarkfinQuality {

    /// The step the configuration's limits match, or `nil` for Auto and settings off the ladder.
    static func option(in configuration: MediaPlaybackConfiguration) -> QualityOption? {
        guard configuration.requestedBitrate != .auto else { return nil }

        return QualityLadder.option(
            maxBitrate: configuration.requestedBitrate.rawValue,
            maxHeight: configuration.maxResolution.rawValue
        )
    }

    /// Where `item`'s choice is kept for this profile, or `nil` when nothing is remembered for it.
    static func memoryKey(for item: BaseItemDto) -> String? {
        QualityMemory.key(
            isEpisode: item.type == .episode,
            isLiveStream: item.isLiveStream,
            itemID: item.id,
            seasonID: item.seasonID
        )
    }

    static func remembered(for item: BaseItemDto, userID: String) -> QualityOption? {
        guard let key = memoryKey(for: item) else { return nil }

        return StoredValues[.User.starkfinQualityChoices(id: userID)].option(forKey: key)
    }

    static func remember(_ option: QualityOption, for item: BaseItemDto, userID: String) {
        guard let key = memoryKey(for: item) else { return }

        var choices = StoredValues[.User.starkfinQualityChoices(id: userID)]
        choices.remember(option.id, forKey: key)
        StoredValues[.User.starkfinQualityChoices(id: userID)] = choices
    }

    /// A stream that failed before it started: if it was at the step remembered for its movie or season,
    /// that step is forgotten, so Retry and later plays start at the profile's setting instead of failing
    /// the same way (NER-866 L3). Returns whether it was forgotten.
    static func streamDidFail(_ configuration: MediaPlaybackConfiguration, for item: BaseItemDto, userID: String) -> Bool {
        guard let key = memoryKey(for: item), let failed = option(in: configuration) else { return false }

        var choices = StoredValues[.User.starkfinQualityChoices(id: userID)]
        guard choices.forget(failed.id, forKey: key) else { return false }

        StoredValues[.User.starkfinQualityChoices(id: userID)] = choices
        return true
    }

    /// The profile's setting as the start rules see it.
    static var defaultSetting: StartQuality.DefaultSetting {
        switch Defaults[.VideoPlayer.Playback.appMaximumBitrate] {
        case .auto: .auto
        case .max: .original
        default: .fixed
        }
    }

    /// What the setting is called in the panel: "Auto", "Original" or the bitrate.
    static var defaultTitle: String {
        let bitrate = Defaults[.VideoPlayer.Playback.appMaximumBitrate]
        return bitrate == .max ? QualityLadder.original.title : bitrate.displayTitle
    }

    /// Applies the start rules once per item, before the server negotiates its first stream: a
    /// remembered choice for this file or season, else the profile's setting (so a bitrate carried over
    /// from the previous episode doesn't follow into a new season). With Original set and the line
    /// measured slower than the file, asks before playing; the answer is remembered like a choice from
    /// the panel. A reload of the same item keeps the limits it asks for (a panel pick, or a remote
    /// bitrate command).
    static func prepare(
        _ configuration: MediaPlaybackConfiguration,
        item: BaseItemDto,
        source: MediaSourceInfo,
        userSession: UserSession
    ) async throws -> MediaPlaybackConfiguration {
        guard !configuration.starkfinQualityResolved, memoryKey(for: item) != nil else { return configuration }

        let userID = userSession.user.id
        let remembered = remembered(for: item, userID: userID)
        let setting = defaultSetting

        var measured: Int?
        if StartQuality.needsMeasurement(remembered: remembered, setting: setting, fileBitrate: source.bitrate) {
            // A test that fails or runs out of time shouldn't stop a play the profile asked for at Original.
            measured = try? await StarkfinBitrateTest.measuredMaxBitrate(
                testSize: configuration.bitrateTestSize,
                userSession: userSession
            )
            try Task.checkCancellation()
        }

        // `qaDecision` is the decision as it is outside Debug QA (NER-1028, `-StarkfinQASlowLine`).
        let decision = StarkfinRemoteQuality.qaDecision(
            StartQuality.decide(
                remembered: remembered,
                setting: setting,
                fileBitrate: source.bitrate,
                measuredBitrate: measured
            ),
            remembered: remembered,
            fileBitrate: source.bitrate
        )

        var configuration = configuration
        configuration.starkfinQualityResolved = true

        switch decision {
        case .playDefault:
            configuration.requestedBitrate = Defaults[.VideoPlayer.Playback.appMaximumBitrate]
            configuration.maxResolution = Defaults[.VideoPlayer.Playback.appMaximumResolution]

        case let .play(option):
            configuration.requestedBitrate = option.playbackBitrate
            configuration.maxResolution = option.playbackResolution

        case let .ask(suggested):
            // NER-1028 R6: only when the question is asked, the title is reported first, paused at its start, so a
            // phone's remote shows it with Quality, which answers the question (`StarkfinRemoteQuality`). The report
            // belongs to the player loading this title, which ends it once if nothing plays (C2).
            let early = QualityQuestionRules.earlyReport(
                for: decision,
                itemID: item.id,
                mediaSourceID: source.id,
                startTicks: configuration.startSeconds?.ticks
            )
            var earlyHandle: StarkfinQualityQuestionReport.Handle?
            if let early {
                earlyHandle = await StarkfinQualityQuestionReport.begin(
                    early,
                    savedPositionTicks: item.userData?.playbackPositionTicks,
                    mediaSession: Container.shared.mediaPlayerManager().currentSession,
                    userSession: userSession
                )
            }

            let answer = await StarkfinQualityPrompt.shared.ask(
                suggested: suggested,
                fileBitrate: source.bitrate ?? 0,
                measuredBitrate: measured ?? 0
            )

            guard let chosen = answer else {
                // No answer (a remote's Stop, the player closed): the early report ends, in its own task, so a
                // cancelled resolve doesn't cancel the report too.
                if let earlyHandle {
                    StarkfinQualityQuestionReport.unanswered(earlyHandle)
                }
                throw CancellationError()
            }

            remember(chosen, for: item, userID: userID)
            configuration.requestedBitrate = chosen.playbackBitrate
            configuration.maxResolution = chosen.playbackResolution
        }

        return configuration
    }

    /// A pick from the panel: the stream reloads at the current position (upstream's `setBitrate` path),
    /// and the pick is remembered for the profile once that stream starts (`pickDidStart`), so a step the
    /// server can't serve isn't kept for the movie or season (NER-797). While the open stuck-clock bug
    /// holds the clock at 0:00 on a transcoded start (NER-791), that position is 0, so the reload starts over.
    static func choose(_ option: QualityOption, in mediaSession: MediaSession) {
        mediaSession.starkfinSetQuality(bitrate: option.playbackBitrate, resolution: option.playbackResolution)
    }

    /// A pick's stream has started: remembers the step it plays at.
    static func pickDidStart(_ configuration: MediaPlaybackConfiguration, for item: BaseItemDto, userID: String) {
        guard configuration.starkfinQualityReload, let picked = option(in: configuration) else { return }

        remember(picked, for: item, userID: userID)
    }
}

extension MediaSession {

    /// The item that was playing is between streams after a Quality pick, and the new one isn't ready yet.
    /// `playbackItem` is down for the first part; the intent carries the item and the limits asked for
    /// throughout. Only a pick sets the flag, a new item starts without it, and it is cleared once the
    /// pick's stream starts, so this is never true while an item first loads (NER-807) or for a later
    /// reload of the item (NER-866 L2).
    var starkfinIsReloading: Bool {
        starkfinIsStartingStream && intent.configuration.starkfinQualityReload
    }

    /// A stream is loading and isn't ready yet: an item's first stream, the next item's, or a pick's.
    /// `intent` holds the item and the position it starts from throughout.
    var starkfinIsStartingStream: Bool {
        (state == .loadingItem || state == .preparing) && !playbackState.isReady
    }
}

/// Upstream runs `GET /Playback/BitrateTest` before every Auto play (about 5 s on the TV). One result
/// serves every play on the same server for `BitrateTestCache.lifetime`, in memory only; plays that start
/// together share one test; a test gets `BitrateTest.timeout` and no more (NER-820).
@MainActor
enum StarkfinBitrateTest {

    private static var cache: [String: BitrateTestCache] = [:]

    /// The test running for each server, for the next play to join.
    private static var inFlight: [String: Task<Int?, Error>] = [:]

    /// Upstream's limits for a measurement.
    private static let range = PlaybackBitrate.kbps420.rawValue ... Int(Int32.max)

    /// The cached measurement when fresh, else a new one (the same test and formula as upstream), shared
    /// with any other play waiting on it. `nil` when the test ran out of time: the caller plays without
    /// it, and the next play tests again.
    static func measuredMaxBitrate(testSize: PlaybackBitrateTestSize, userSession: UserSession) async throws -> Int? {
        let serverID = userSession.server.id

        if let fresh = cache[serverID]?.value(at: .now) {
            return fresh
        }

        if let running = inFlight[serverID] {
            return try await wait(for: running)
        }

        let task = Task<Int?, Error> {
            defer { inFlight[serverID] = nil }

            return try await measure(testSize: testSize, userSession: userSession)
        }
        inFlight[serverID] = task

        return try await wait(for: task)
    }

    /// Plays waiting on a test, by request.
    private static var waiters: [UUID: CheckedContinuation<Int?, Error>] = [:]

    /// The test's result, or `CancellationError` as soon as the waiting play is cancelled (closed, or
    /// superseded by a pick). Awaiting `Task.value` alone would hold that play until the test ends, up to
    /// `BitrateTest.timeout` (NER-866 L4). The test itself carries on, for a play that joins it and the cache.
    private static func wait(for test: Task<Int?, Error>) async throws -> Int? {
        let id = UUID()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }

                waiters[id] = continuation

                Task { @MainActor in
                    let result = await test.result
                    finishWaiting(id, with: result)
                }
            }
        } onCancel: {
            Task { @MainActor in
                finishWaiting(id, with: .failure(CancellationError()))
            }
        }
    }

    private static func finishWaiting(_ id: UUID, with result: Result<Int?, Error>) {
        waiters.removeValue(forKey: id)?.resume(with: result)
    }

    /// The server limit for an Auto play whose test ran out of time: the most the line could have carried.
    static func limitAfterTimeout(testSize: PlaybackBitrateTestSize) -> Int {
        BitrateTest.limitAfterTimeout(bytes: testSize.rawValue, range: range)
    }

    private static func measure(testSize: PlaybackBitrateTestSize, userSession: UserSession) async throws -> Int? {
        let request = Paths.getBitrateTestBytes(size: testSize.rawValue)
        let start = ContinuousClock.now

        // The test against the clock: whichever finishes first decides, and the other is cancelled.
        let finished = try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                _ = try await userSession.send(request)
                return true
            }
            group.addTask {
                try await Task.sleep(for: BitrateTest.timeout)
                return false
            }

            let first = try await group.next() ?? false
            group.cancelAll()

            return first
        }

        // A timed-out test isn't cached: a stalled server shouldn't stand for the line for fifteen minutes.
        guard finished else { return nil }

        let result = BitrateTest.bitrate(bytes: testSize.rawValue, seconds: start.duration(to: .now).seconds, range: range)

        cache[userSession.server.id] = BitrateTestCache(bitrate: result, measuredAt: .now)

        return result
    }
}
