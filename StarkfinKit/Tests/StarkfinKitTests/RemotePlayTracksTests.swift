//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct RemotePlayTracksTests {

    private func picks(
        audio: Int? = 2,
        subtitle: Int? = 5,
        sent: String? = nil,
        first: String? = "aaaa",
        played: String? = "aaaa",
        playsSentItem: Bool = true
    ) -> TrackPicks {
        RemotePlayTracks.picks(
            audio: audio,
            subtitle: subtitle,
            sentMediaSourceID: sent,
            firstMediaSourceID: first,
            playedMediaSourceID: played,
            playsSentItem: playsSentItem
        )
    }

    @Test
    func `the phone's tracks pass to the item it sent, in the version it named`() {
        #expect(picks(sent: "bbbb", played: "bbbb") == TrackPicks(audio: 2, subtitle: 5))
        #expect(picks(sent: "BB-BB", played: "bbbb") == TrackPicks(audio: 2, subtitle: 5))
    }

    @Test
    func `with no version named, they belong to the item's first`() {
        #expect(picks(sent: nil, first: "aaaa", played: "aaaa") == TrackPicks(audio: 2, subtitle: 5))
        #expect(picks(sent: nil, first: "aaaa", played: "bbbb") == TrackPicks())
    }

    @Test
    func `another version drops them`() {
        // A version the item doesn't have: the TV plays its first, so the phone's indexes don't fit.
        #expect(picks(sent: "cccc", first: "aaaa", played: "aaaa") == TrackPicks())
        #expect(picks(sent: "aaaa", played: nil) == TrackPicks())
    }

    @Test
    func `a series' next up isn't the item sent, so it plays by the normal rules`() {
        #expect(picks(playsSentItem: false) == TrackPicks())
    }

    @Test
    func `subtitles Off passes; a negative audio index or one below Off doesn't`() {
        #expect(picks(audio: -1, subtitle: -1) == TrackPicks(subtitle: -1))
        #expect(picks(audio: nil, subtitle: -2) == TrackPicks())
    }

    // MARK: - What counts as a viewer's pick: what's remembered, and what the play takes as a pick

    private func remembered(
        _ picks: TrackPicks,
        defaultAudio: Int? = 1,
        defaultSubtitle: Int? = 3
    ) -> TrackPicks {
        RemotePlayTracks.viewerPicks(picks, defaultAudio: defaultAudio, defaultSubtitle: defaultSubtitle)
    }

    @Test
    func `a pick that isn't the server default is remembered`() {
        #expect(remembered(TrackPicks(audio: 2, subtitle: 5)) == TrackPicks(audio: 2, subtitle: 5))
        #expect(remembered(TrackPicks(subtitle: -1)) == TrackPicks(subtitle: -1))
    }

    @Test
    func `a pick equal to the default isn't remembered`() {
        #expect(remembered(TrackPicks(audio: 1, subtitle: 3)) == TrackPicks())
    }

    @Test
    func `no pick isn't remembered`() {
        #expect(remembered(TrackPicks()) == TrackPicks())
    }

    @Test
    func `the two kinds are decided independently`() {
        #expect(remembered(TrackPicks(audio: 1, subtitle: 5)) == TrackPicks(subtitle: 5))
        #expect(remembered(TrackPicks(audio: 2, subtitle: 3)) == TrackPicks(audio: 2))
    }

    @Test
    func `with no default audio, any audio pick is remembered`() {
        #expect(remembered(TrackPicks(audio: 0, subtitle: 3), defaultAudio: nil) == TrackPicks(audio: 0))
    }

    @Test
    func `with no default subtitle, Off is the default`() {
        #expect(remembered(TrackPicks(subtitle: -1), defaultSubtitle: nil) == TrackPicks())
        #expect(remembered(TrackPicks(subtitle: 5), defaultSubtitle: nil) == TrackPicks(subtitle: 5))
    }

    // MARK: - What a phone's Play starts with (controller's ruling on I2, as Q3b)

    /// The play's picks first, then the show memory for the kinds still unset, as `MediaPlaybackConfiguration.prepare`
    /// fills them. Server defaults: audio 1 (the original), subtitle 3 (worked out for the original).
    private func start(phone sent: TrackPicks, memory: TrackPicks) -> TrackPicks {
        let played = RemotePlayTracks.viewerPicks(sent, defaultAudio: 1, defaultSubtitle: 3)

        return TrackPicks(audio: played.audio ?? memory.audio, subtitle: played.subtitle ?? memory.subtitle)
    }

    @Test
    func `a default-index audio from jellyfin-web doesn't beat the show memory`() {
        // jellyfin-web sends its item page's values, which are the server defaults unless changed.
        #expect(start(phone: TrackPicks(audio: 1, subtitle: 3), memory: TrackPicks(audio: 2, subtitle: -1))
            == TrackPicks(audio: 2, subtitle: -1))
    }

    @Test
    func `an audio-only change with the default subtitle doesn't force the original's subtitle onto the dub`() {
        // The phone changed the audio to the dub (2) and still sent the item page's subtitle: the server default,
        // worked out for the original audio. With no memory, the subtitle stays unset, so the automatic rule decides
        // it for the dub (rule 2.3).
        #expect(start(phone: TrackPicks(audio: 2, subtitle: 3), memory: TrackPicks()) == TrackPicks(audio: 2))
    }

    @Test
    func `a pick that isn't the server default still beats the show memory`() {
        #expect(start(phone: TrackPicks(audio: 0, subtitle: 5), memory: TrackPicks(audio: 2, subtitle: -1))
            == TrackPicks(audio: 0, subtitle: 5))
    }
}
