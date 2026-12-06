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

/// The remote (iOS part 4 spec §2; plan rulings P12–P14): what it shows for the TV's title, and which buttons a TV gets.
struct CompanionRemoteTests {

    private let now = CompanionFixtures.now
    private let english = Locale(identifier: "en_US")

    private func state(_ session: CompanionSession) -> CompanionRemoteState? {
        CompanionRemote.state(for: session, locale: english)
    }

    @Test
    func `nothing playing gives no remote`() {
        #expect(state(CompanionFixtures.session()) == nil)
        #expect(CompanionRemote.buttons(for: CompanionFixtures.session()).isEmpty)
    }

    @Test
    func `an episode reads its series, then the episode, and a movie its year`() {
        #expect(state(CompanionFixtures.session(nowPlaying: CompanionFixtures.episode))?.title == PlayerTitle(
            title: "Severance",
            subtitle: "S1:E2 · Half Loop"
        ))
        #expect(state(CompanionFixtures.session(nowPlaying: CompanionFixtures.movie))?.title == PlayerTitle(
            title: "Dune",
            subtitle: "2021"
        ))
    }

    @Test
    func `the position is the one Jellyfin reports while playing, however old the TV's last report`() {
        // Jellyfin runs a playing session's position on by itself between the TV's reports, so adding the time since
        // `LastPlaybackCheckIn` counted it twice (Task 5 QA: the remote ran seconds ahead of the TV).
        let session = CompanionFixtures.session(
            lastPlaybackCheckIn: now.addingTimeInterval(-4),
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(positionTicks: 6_000_000_000)
        )
        #expect(state(session)?.positionTicks == 6_000_000_000)

        let stale = CompanionFixtures.session(
            lastPlaybackCheckIn: now.addingTimeInterval(-60),
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(positionTicks: 6_000_000_000)
        )
        #expect(state(stale)?.positionTicks == 6_000_000_000)
    }

    @Test
    func `a paused position stays where the TV reported it`() {
        let session = CompanionFixtures.session(
            lastPlaybackCheckIn: now.addingTimeInterval(-4),
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(positionTicks: 6_000_000_000, isPaused: true)
        )

        #expect(state(session)?.positionTicks == 6_000_000_000)
    }

    @Test
    func `the position stays within the title`() {
        let pastTheEnd = CompanionFixtures.session(
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(positionTicks: 30_100_000_000)
        )
        #expect(state(pastTheEnd)?.positionTicks == 30_000_000_000)

        let negative = CompanionFixtures.session(
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(positionTicks: -5)
        )
        #expect(state(negative)?.positionTicks == 0)

        let unreported = CompanionFixtures.session(nowPlaying: CompanionFixtures.episode)
        #expect(state(unreported)?.positionTicks == 0)
    }

    @Test
    func `elapsed and remaining read as the player's`() {
        let session = CompanionFixtures.session(
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(positionTicks: 7_540_000_000, isPaused: true)
        )

        #expect(state(session)?.elapsed == "12:34")
        #expect(state(session)?.remaining == "-37:26")
    }

    @Test
    func `seeking stays within the title`() {
        #expect(CompanionRemote.seekTarget(fromTicks: 50_000_000, bySeconds: -10, runtimeTicks: 30_000_000_000) == 0)
        #expect(CompanionRemote.seekTarget(fromTicks: 29_900_000_000, bySeconds: 30, runtimeTicks: 30_000_000_000) == 30_000_000_000)
        #expect(CompanionRemote.seekTarget(fromTicks: 1_000_000_000, bySeconds: 30, runtimeTicks: nil) == 1_300_000_000)
    }

    @Test
    func `an Apple TV episode gets the transport, previous and next, and tracks, without volume`() {
        let session = CompanionFixtures.session(nowPlaying: CompanionFixtures.episode)

        #expect(
            CompanionRemote.buttons(for: session)
                == [.playPause, .stop, .seek, .skipBack, .skipForward, .previous, .next, .audio, .subtitles]
        )
    }

    @Test
    func `a Samsung movie gets volume, without previous and next`() {
        let session = CompanionFixtures.session(
            client: "Starkfin Tizen",
            supportedCommands: CompanionFixtures.samsungCommands,
            nowPlaying: CompanionFixtures.movie
        )

        #expect(CompanionRemote.buttons(for: session) == [.playPause, .stop, .seek, .skipBack, .skipForward, .volume])
    }

    @Test
    func `without a runtime there's no slider or skipping`() {
        let live = CompanionNowPlaying(itemID: "live-1", kind: .other, name: "News")

        #expect(CompanionRemote.buttons(for: CompanionFixtures.session(nowPlaying: live)) == [.playPause, .stop])
    }

    @Test
    func `tracks are offered only when the TV can switch them`() {
        let session = CompanionFixtures.session(supportedCommands: [], nowPlaying: CompanionFixtures.episode)

        #expect(CompanionRemote.buttons(for: session) == [.playPause, .stop, .seek, .skipBack, .skipForward, .previous, .next])
    }

    @Test
    func `the playing tracks are marked, and subtitles show Off when off`() {
        let playing = state(CompanionFixtures.session(
            nowPlaying: CompanionFixtures.episode,
            playState: CompanionPlayState(audioStreamIndex: 2, subtitleStreamIndex: 3)
        ))
        #expect(playing?.audioOptions == [
            TrackOption(index: 1, title: "English", isSelected: false),
            TrackOption(index: 2, title: "French", isSelected: true),
        ])
        #expect(playing?.subtitleOptions == [
            TrackOption(index: -1, title: "Off", isSelected: false),
            TrackOption(index: 3, title: "English", isSelected: true),
        ])

        let off = [
            CompanionPlayState(subtitleStreamIndex: -1),
            CompanionPlayState(subtitleStreamIndex: nil),
        ].map { state(CompanionFixtures.session(nowPlaying: CompanionFixtures.episode, playState: $0))?.subtitleOptions }
        for options in off {
            #expect(options == [
                TrackOption(index: -1, title: "Off", isSelected: true),
                TrackOption(index: 3, title: "English", isSelected: false),
            ])
        }
    }

    @Test
    func `volume and mute come from the TV`() {
        let session = CompanionFixtures.session(
            supportedCommands: CompanionFixtures.samsungCommands,
            nowPlaying: CompanionFixtures.movie,
            playState: CompanionPlayState(volumeLevel: 35, isMuted: true)
        )

        #expect(state(session)?.volumeLevel == 35)
        #expect(state(session)?.isMuted == true)
    }

    // MARK: - Ends at (NER-1061)

    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func endsAt(_ session: CompanionSession, now: Date? = nil, draggedTo dragged: Int? = nil) -> String? {
        CompanionRemote.endsAtLabel(
            for: session,
            now: now ?? noon,
            draggedToTicks: dragged,
            locale: english,
            timeZone: TimeZone(identifier: "UTC")!
        )
    }

    private func moviePlaying(atTicks position: Int, isPaused: Bool = false) -> CompanionSession {
        CompanionFixtures.session(
            nowPlaying: CompanionFixtures.movie,
            playState: CompanionPlayState(positionTicks: position, isPaused: isPaused)
        )
    }

    @Test
    func `ends at is the runtime left from the reported position`() {
        // 1_800_000_000 is 08:00:00 UTC. The movie runs 9,300 s; halfway leaves 4,650 s (1 h 17 min 30 s): 09:17:30.
        let session = moviePlaying(atTicks: 46_500_000_000)

        #expect(endsAt(session) == "Ends at 9:17\u{202F}AM")
    }

    @Test
    func `ends at moves on with the clock`() {
        let session = moviePlaying(atTicks: 46_500_000_000)

        // A minute later: 09:18:30.
        #expect(endsAt(session, now: noon.addingTimeInterval(60)) == "Ends at 9:18\u{202F}AM")
    }

    @Test
    func `a paused title still gets its ends at, from now`() {
        // Paused 10 minutes in (600 s): 8,700 s left, 08:00 + 2 h 25 min = 10:25. A minute later, 10:26.
        let session = moviePlaying(atTicks: 6_000_000_000, isPaused: true)

        #expect(endsAt(session) == "Ends at 10:25\u{202F}AM")
        #expect(endsAt(session, now: noon.addingTimeInterval(60)) == "Ends at 10:26\u{202F}AM")
    }

    @Test
    func `dragging the slider works ends at out from the dragged position`() {
        // The TV is 10 minutes in; dragged to 2 h (7,200 s), 2,100 s are left: 08:35.
        let session = moviePlaying(atTicks: 6_000_000_000)

        #expect(endsAt(session, draggedTo: 72_000_000_000) == "Ends at 8:35\u{202F}AM")
        #expect(endsAt(session) == "Ends at 10:25\u{202F}AM")
        // Dragged past the end, it's the end: nothing left.
        #expect(endsAt(session, draggedTo: 999_000_000_000) == nil)
        // Before the start counts as the start: 9,300 s left, 10:35.
        #expect(endsAt(session, draggedTo: -5) == "Ends at 10:35\u{202F}AM")
    }

    @Test
    func `a reported position past the runtime leaves nothing, so no ends at`() {
        #expect(endsAt(moviePlaying(atTicks: 93_000_000_000)) == nil)
        #expect(endsAt(moviePlaying(atTicks: 200_000_000_000)) == nil)
    }

    @Test
    func `no ends at without a reported position, a runtime, or a title`() {
        #expect(endsAt(CompanionFixtures.session(nowPlaying: CompanionFixtures.movie, playState: CompanionPlayState())) == nil)
        #expect(endsAt(CompanionFixtures.session()) == nil)

        var noRuntime = CompanionFixtures.movie
        noRuntime.runtimeTicks = nil
        #expect(endsAt(CompanionFixtures.session(
            nowPlaying: noRuntime,
            playState: CompanionPlayState(positionTicks: 1_000_000_000)
        )) == nil)
    }
}
