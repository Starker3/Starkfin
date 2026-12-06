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

/// The remote's lower half (NER-1028): which rows a TV gets, which quality is ticked, and what Quality sends.
struct CompanionRemoteListTests {

    private func playing(_ item: CompanionNowPlaying = CompanionFixtures.movie, transcode: Int? = nil) -> CompanionSession {
        var session = CompanionFixtures.session(deviceID: "tvOS_device1", nowPlaying: item)
        session.videoTranscodeBitrate = transcode
        return session
    }

    @Test
    func `an Apple TV episode lists audio, subtitles and quality`() {
        let session = CompanionFixtures.session(nowPlaying: CompanionFixtures.episode)

        #expect(CompanionRemoteList.rows(for: session) == [.audio, .subtitles, .quality])
    }

    @Test
    func `a Samsung movie lists volume and mute`() {
        let session = CompanionFixtures.session(
            client: "Starkfin Tizen",
            supportedCommands: CompanionFixtures.samsungCommands,
            nowPlaying: CompanionFixtures.movie
        )

        #expect(CompanionRemoteList.rows(for: session) == [.volume, .mute])
    }

    @Test
    func `live TV has no Quality row, and nothing playing lists nothing`() {
        let live = CompanionNowPlaying(itemID: "channel-1", kind: .other, name: "News", isLive: true)

        #expect(!CompanionRemoteList.rows(for: CompanionFixtures.session(nowPlaying: live)).contains(.quality))
        #expect(CompanionRemoteList.rows(for: CompanionFixtures.session()).isEmpty)
    }

    @Test
    func `the TV's transcode ticks the step it fits under`() {
        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 9_600_000), lastChoice: nil)?.id == "1080p-10000000")
        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 20_000_000), lastChoice: nil)?.id == "1080p-20000000")
        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 1_000_000), lastChoice: nil)?.id == "480p-1500000")
        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 40_000_000), lastChoice: nil) == QualityLadder.original)
    }

    @Test
    func `otherwise the phone's last choice for this title on this TV is ticked`() {
        let choice = CompanionQualityChoice(deviceID: "tvOS_device1", itemID: "movie-1", optionID: "720p-3000000")

        #expect(CompanionRemoteList.currentQuality(for: playing(), lastChoice: choice)?.id == "720p-3000000")
        #expect(CompanionRemoteList.currentQuality(for: playing(CompanionFixtures.episode), lastChoice: choice) == nil)
        #expect(CompanionRemoteList.currentQuality(
            for: playing(),
            lastChoice: CompanionQualityChoice(deviceID: "tvOS_bedroom", itemID: "movie-1", optionID: "720p-3000000")
        ) == nil)
        #expect(CompanionRemoteList.currentQuality(for: playing(), lastChoice: nil) == nil)
    }

    @Test
    func `the TV's transcode wins over the phone's choice`() {
        let choice = CompanionQualityChoice(deviceID: "tvOS_device1", itemID: "movie-1", optionID: "720p-3000000")

        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 5_800_000), lastChoice: choice)?.id == "720p-6000000")
    }

    @Test
    func `a pick holds while the TV still reports the transcode it had at the pick`() {
        let choice = CompanionQualityChoice(
            deviceID: "tvOS_device1", itemID: "movie-1", optionID: "720p-3000000", bitrateAtPick: 9_600_000
        )

        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 9_600_000), lastChoice: choice)?.id == "720p-3000000")
    }

    @Test
    func `a transcode that differs from the one at the pick is followed`() {
        let choice = CompanionQualityChoice(
            deviceID: "tvOS_device1", itemID: "movie-1", optionID: "720p-3000000", bitrateAtPick: 9_600_000
        )

        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 2_900_000), lastChoice: choice)?.id == "720p-3000000")
        #expect(CompanionRemoteList.currentQuality(for: playing(transcode: 5_800_000), lastChoice: choice)?.id == "720p-6000000")
        #expect(CompanionRemoteList.currentQuality(for: playing(), lastChoice: choice)?.id == "720p-3000000")
    }

    @Test
    func `a pick for another title no longer holds`() {
        let choice = CompanionQualityChoice(
            deviceID: "tvOS_device1", itemID: "movie-1", optionID: "720p-3000000", bitrateAtPick: 9_600_000
        )

        #expect(CompanionRemoteList.currentQuality(for: playing(CompanionFixtures.episode, transcode: 9_600_000), lastChoice: choice)?
            .id == "1080p-10000000")
    }

    @Test
    func `a remote bitrate becomes the nearest step at or below it`() {
        #expect(QualityLadder.option(forRemoteBitrate: 360_000_000) == QualityLadder.original)
        #expect(QualityLadder.option(forRemoteBitrate: 500_000_000) == QualityLadder.original)
        #expect(QualityLadder.option(forRemoteBitrate: 120_000_000).id == "1080p-20000000")
        #expect(QualityLadder.option(forRemoteBitrate: 20_000_000).id == "1080p-20000000")
        #expect(QualityLadder.option(forRemoteBitrate: 15_000_000).id == "1080p-10000000")
        #expect(QualityLadder.option(forRemoteBitrate: 1_000_000).id == "480p-1500000")
    }

    @Test
    func `each step sends its own bitrate, and Original the top`() {
        #expect(CompanionRemoteList.bitrate(for: QualityLadder.original) == 360_000_000)
        #expect(CompanionRemoteList.qualityOptions == QualityLadder.options)

        for option in CompanionRemoteList.qualityOptions {
            #expect(QualityLadder.option(forRemoteBitrate: CompanionRemoteList.bitrate(for: option)) == option)
        }
    }

    @Test
    func `a title paused at its start, while the TV's speed check asks, has the Quality row`() {
        // The Apple TV's early report while its slow-line question shows (plan ruling Q7): paused at the start.
        let asking = CompanionFixtures.session(
            nowPlaying: CompanionFixtures.movie,
            playState: CompanionPlayState(positionTicks: 0, isPaused: true)
        )

        #expect(CompanionRemoteList.rows(for: asking).contains(.quality))
        #expect(CompanionRemote.state(for: asking)?.isPaused == true)
    }

    @Test
    func `the rows' words`() {
        #expect(CompanionCopy.audio == "Audio")
        #expect(CompanionCopy.subtitles == "Subtitles")
        #expect(CompanionCopy.quality == "Quality")
        #expect(CompanionCopy.volume == "Volume")
        #expect(CompanionCopy.mute == "Mute")
    }
}
