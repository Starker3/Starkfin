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

/// The remote keeps the title, with "Loading…", while the TV restarts the stream after a quality, audio or subtitle
/// change (NER-1031, owner 22 Nov).
struct CompanionReloadTests {

    private let now = CompanionFixtures.now

    private func playing(_ item: CompanionNowPlaying? = CompanionFixtures.episode, id: String = "s1") -> CompanionSession {
        CompanionFixtures.session(id: id, nowPlaying: item, playState: CompanionPlayState(positionTicks: 100))
    }

    private func reload() -> CompanionReload {
        CompanionRemote.reload(for: playing(), now: now)!
    }

    @Test
    func `the stream-changing commands start a reload`() {
        #expect(CompanionReload.startsReload(command: "SetMaxStreamingBitrate"))
        #expect(CompanionReload.startsReload(command: "SetAudioStreamIndex"))
        #expect(CompanionReload.startsReload(command: "SetSubtitleStreamIndex"))
        #expect(!CompanionReload.startsReload(command: "SetVolume"))
        #expect(!CompanionReload.startsReload(command: "Mute"))
    }

    @Test
    func `nothing playing has nothing to reload`() {
        #expect(CompanionRemote.reload(for: playing(nil), now: now) == nil)
    }

    @Test
    func `a read with nothing playing keeps the title and says loading`() {
        let result = CompanionRemote.applyingReload(reload(), to: [playing(nil, id: "s2")], readAt: now.addingTimeInterval(2))

        #expect(result.isReloading)
        #expect(result.reload != nil)
        #expect(result.targets.count == 1)
        #expect(result.targets[0].id == "s2")
        #expect(result.targets[0].nowPlaying?.itemID == CompanionFixtures.episode.itemID)
    }

    @Test
    func `a TV the read didn't list keeps the title too`() {
        let result = CompanionRemote.applyingReload(reload(), to: [], readAt: now.addingTimeInterval(2))

        #expect(result.isReloading)
        #expect(result.targets.first?.nowPlaying?.itemID == CompanionFixtures.episode.itemID)
    }

    @Test
    func `a read showing the item again ends the reload`() {
        let result = CompanionRemote.applyingReload(reload(), to: [playing(id: "s2")], readAt: now.addingTimeInterval(3))

        #expect(!result.isReloading)
        #expect(result.reload == nil)
        #expect(result.targets[0].id == "s2")
    }

    @Test
    func `a read showing another item ends the reload`() {
        let result = CompanionRemote.applyingReload(reload(), to: [playing(CompanionFixtures.movie)], readAt: now.addingTimeInterval(3))

        #expect(!result.isReloading)
        #expect(result.reload == nil)
        #expect(result.targets[0].nowPlaying?.itemID == CompanionFixtures.movie.itemID)
    }

    @Test
    func `after 10 seconds with nothing playing, nothing is playing`() {
        let stillOn = CompanionRemote.applyingReload(reload(), to: [playing(nil)], readAt: now.addingTimeInterval(9.9))
        #expect(stillOn.isReloading)

        let over = CompanionRemote.applyingReload(reload(), to: [playing(nil)], readAt: now.addingTimeInterval(10))
        #expect(!over.isReloading)
        #expect(over.reload == nil)
        #expect(over.targets[0].nowPlaying == nil)
    }

    @Test
    func `another TV's read is left alone`() {
        let other = CompanionFixtures.session(id: "x", deviceID: "other-device", nowPlaying: nil)
        let result = CompanionRemote.applyingReload(reload(), to: [other], readAt: now.addingTimeInterval(2))

        #expect(result.isReloading)
        #expect(result.targets.contains { $0.deviceID == "other-device" && $0.nowPlaying == nil })
    }

    // MARK: - A read from before the TV acted on the command (owner 22 Nov, NER-1031 follow-up)

    /// The TV's last report as the phone read it when the command was sent (the server's time).
    private let checkIn = CompanionFixtures.now.addingTimeInterval(-3)

    private func reported(_ item: CompanionNowPlaying? = CompanionFixtures.episode, at checkIn: Date?) -> CompanionSession {
        CompanionFixtures.session(
            lastPlaybackCheckIn: checkIn,
            nowPlaying: item,
            playState: CompanionPlayState(positionTicks: 100)
        )
    }

    private func reloadAfterReport() -> CompanionReload {
        CompanionRemote.reload(for: reported(at: checkIn), now: now)!
    }

    @Test
    func `the reload keeps the TV's last report before the command`() {
        #expect(reloadAfterReport().checkInAtCommand == checkIn)
        #expect(reload().checkInAtCommand == nil)
    }

    @Test
    func `a read still showing the old stream keeps the reload but shows the TV as it is`() {
        // Jellyfin lists the old stream until the TV's stop report is handled (1.5 s on staging after a transcode). A
        // track change made in place never stops it, so the remote keeps its controls, Pause included (coordinator).
        let result = CompanionRemote.applyingReload(reloadAfterReport(), to: [reported(at: checkIn)], readAt: now.addingTimeInterval(1))

        #expect(!result.isReloading)
        #expect(result.reload != nil)
        #expect(result.targets == [reported(at: checkIn)])
    }

    @Test
    func `a read of the item without a report keeps the reload but shows the TV as it is`() {
        let result = CompanionRemote.applyingReload(reloadAfterReport(), to: [reported(at: nil)], readAt: now.addingTimeInterval(1))

        #expect(!result.isReloading)
        #expect(result.reload != nil)
    }

    @Test
    func `the gap after the old stream's reads says loading`() {
        let first = CompanionRemote.applyingReload(reloadAfterReport(), to: [reported(at: checkIn)], readAt: now.addingTimeInterval(1))
        let gap = CompanionRemote.applyingReload(first.reload, to: [reported(nil, at: checkIn)], readAt: now.addingTimeInterval(2))

        #expect(gap.isReloading)
        #expect(gap.targets[0].nowPlaying?.itemID == CompanionFixtures.episode.itemID)

        let back = CompanionRemote.applyingReload(
            gap.reload,
            to: [reported(at: checkIn.addingTimeInterval(5))],
            readAt: now.addingTimeInterval(3)
        )
        #expect(!back.isReloading)
        #expect(back.reload == nil)
    }

    @Test
    func `the TV's first report after the command ends the reload`() {
        let later = checkIn.addingTimeInterval(4)
        let result = CompanionRemote.applyingReload(reloadAfterReport(), to: [reported(at: later)], readAt: now.addingTimeInterval(2))

        #expect(!result.isReloading)
        #expect(result.reload == nil)
        #expect(result.targets[0].lastPlaybackCheckIn == later)
    }

    @Test
    func `another item ends the reload whatever its report`() {
        let result = CompanionRemote.applyingReload(
            reloadAfterReport(),
            to: [reported(CompanionFixtures.movie, at: checkIn)],
            readAt: now.addingTimeInterval(1)
        )

        #expect(!result.isReloading)
        #expect(result.targets[0].nowPlaying?.itemID == CompanionFixtures.movie.itemID)
    }

    @Test
    func `after 10 seconds the old stream's read shows as it is`() {
        let result = CompanionRemote.applyingReload(reloadAfterReport(), to: [reported(at: checkIn)], readAt: now.addingTimeInterval(10))

        #expect(!result.isReloading)
        #expect(result.reload == nil)
    }

    @Test
    func `Pause and Play are sent as Pause and Unpause, which the TV takes while it restarts the stream`() {
        #expect(CompanionRemote.playstateCommand(pausing: true) == "Pause")
        #expect(CompanionRemote.playstateCommand(pausing: false) == "Unpause")
    }

    @Test
    func `no reload changes nothing`() {
        let targets = [playing(nil)]
        let result = CompanionRemote.applyingReload(nil, to: targets, readAt: now)

        #expect(result.targets == targets)
        #expect(!result.isReloading)
        #expect(result.reload == nil)
    }
}
