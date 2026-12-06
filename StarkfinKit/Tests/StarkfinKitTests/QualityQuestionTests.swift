//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// The slow-line question and a phone's remote (NER-1028 R6): the TV reports the title early only when it asks, and
/// takes only Stop (and Quality) from a remote while the question shows.
struct QualityQuestionTests {

    private let asking = StartQuality.Decision.ask(suggested: QualityLadder.options[3])

    @Test
    func `only a start that asks the question reports early`() {
        #expect(QualityQuestionRules.earlyReport(for: asking, itemID: "movie-1", mediaSourceID: "source-1", startTicks: 0) != nil)
        #expect(QualityQuestionRules.earlyReport(for: .playDefault, itemID: "movie-1", mediaSourceID: "source-1", startTicks: 0) == nil)
        #expect(QualityQuestionRules.earlyReport(
            for: .play(QualityLadder.original),
            itemID: "movie-1",
            mediaSourceID: "source-1",
            startTicks: 0
        ) == nil)
    }

    @Test
    func `the early report is the title paused at its start, with the version it will play`() {
        let report = QualityQuestionRules.earlyReport(for: asking, itemID: "movie-1", mediaSourceID: "source-1", startTicks: 12_000_000_000)

        #expect(report == EarlyPlaybackReport(itemID: "movie-1", mediaSourceID: "source-1", positionTicks: 12_000_000_000, isPaused: true))
    }

    @Test
    func `no start is the beginning, never below it, and an empty version is none`() {
        #expect(QualityQuestionRules.earlyReport(for: asking, itemID: "movie-1", mediaSourceID: nil, startTicks: nil)?.positionTicks == 0)
        #expect(QualityQuestionRules.earlyReport(for: asking, itemID: "movie-1", mediaSourceID: nil, startTicks: -5)?.positionTicks == 0)
        #expect(QualityQuestionRules.earlyReport(for: asking, itemID: "movie-1", mediaSourceID: "", startTicks: 0)?.mediaSourceID == nil)
    }

    @Test
    func `without an item id nothing is reported`() {
        #expect(QualityQuestionRules.earlyReport(for: asking, itemID: nil, mediaSourceID: "source-1", startTicks: 0) == nil)
        #expect(QualityQuestionRules.earlyReport(for: asking, itemID: "", mediaSourceID: "source-1", startTicks: 0) == nil)
    }

    @Test
    func `while the question shows, Stop closes it and the other commands are ignored`() {
        #expect(QualityQuestionRules.remoteAction(command: "Stop", isAsking: true) == .closeQuestion)

        for command in ["PlayPause", "Pause", "Unpause", "Seek", "NextTrack", "PreviousTrack", "Rewind", "FastForward", nil] as [String?] {
            #expect(QualityQuestionRules.remoteAction(command: command, isAsking: true) == .ignore)
        }
    }

    @Test
    func `otherwise every command is handled as today`() {
        for command in ["Stop", "Pause", "Seek", nil] as [String?] {
            #expect(QualityQuestionRules.remoteAction(command: command, isAsking: false) == .handle)
        }
    }

    // MARK: How the early report ends (controller rulings C2 and C6)

    private let start = EarlyPlaybackReport(itemID: "movie-1", mediaSourceID: "source-1", positionTicks: 11_500_000_000)

    @Test
    func `the stop keeps the saved resume point: the title's saved position when it has one`() {
        // From the beginning over a saved resume at 20 min: the stop leaves the resume where it was (C6).
        let fromBeginning = EarlyPlaybackReport(itemID: "movie-1", mediaSourceID: "source-1", positionTicks: 0)

        #expect(QualityQuestionRules.earlyStop(for: fromBeginning, savedPositionTicks: 12_000_000_000)
            == EarlyPlaybackReport(itemID: "movie-1", mediaSourceID: "source-1", positionTicks: 12_000_000_000, isPaused: true))
        #expect(QualityQuestionRules.earlyStop(for: start, savedPositionTicks: 12_000_000_000).positionTicks == 12_000_000_000)
    }

    @Test
    func `with no saved position the stop is where the early report started`() {
        #expect(QualityQuestionRules.earlyStop(for: start, savedPositionTicks: nil) == start)
        #expect(QualityQuestionRules.earlyStop(for: start, savedPositionTicks: 0) == start)
        #expect(QualityQuestionRules.earlyStop(for: start, savedPositionTicks: -1) == start)
    }

    @Test
    func `the early report ends once, for the first way it can end without playing`() {
        for event in [EarlyReportEnding.Event.unanswered, .streamFailed, .playerLeft] {
            var ending = EarlyReportEnding()

            let sendsStop = ending.settle(event)
            #expect(sendsStop)
            #expect(ending.isSettled)

            for later in [EarlyReportEnding.Event.unanswered, .streamFailed, .playerLeft, .playerReported] {
                let sendsAgain = ending.settle(later)
                #expect(!sendsAgain)
            }
        }
    }

    @Test
    func `once the player's own start report went out, the early report is never ended separately`() {
        var ending = EarlyReportEnding()

        let sendsStop = ending.settle(.playerReported)
        #expect(!sendsStop)
        #expect(ending.isSettled)

        for later in [EarlyReportEnding.Event.unanswered, .streamFailed, .playerLeft] {
            let sendsLater = ending.settle(later)
            #expect(!sendsLater)
        }
    }

    @Test
    func `the player's state says how the early report ends`() {
        #expect(QualityQuestionRules.ending(for: .starting, isReportedItem: true) == nil)
        #expect(QualityQuestionRules.ending(for: .playing, isReportedItem: true) == .playerReported)
        #expect(QualityQuestionRules.ending(for: .failed, isReportedItem: true) == .streamFailed)
        #expect(QualityQuestionRules.ending(for: .stopped, isReportedItem: true) == .playerLeft)
    }

    @Test
    func `a player that moved to another title has left the reported one`() {
        for state in [EarlyReportPlayerState.starting, .playing, .failed, .stopped] {
            #expect(QualityQuestionRules.ending(for: state, isReportedItem: false) == .playerLeft)
        }
    }
}
