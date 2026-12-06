//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct PlayerControlsPlanTests {

    private let movie = PlayerContext(
        hasAudioTracks: true,
        hasSubtitleTracks: true,
        supportsOffsets: true
    )

    private let episode = PlayerContext(
        isEpisode: true,
        hasAudioTracks: true,
        hasSubtitleTracks: true,
        hasNextEpisode: true,
        hasEpisodeQueue: true,
        supportsOffsets: true
    )

    @Test
    func `movie overlay has play from beginning, subtitles and audio only`() {
        #expect(PlayerControlsPlan.overlayButtons(for: movie) == [.startOver, .subtitles, .audio])
    }

    @Test
    func `episode overlay adds next episode`() {
        #expect(PlayerControlsPlan.overlayButtons(for: episode) == [.startOver, .subtitles, .audio, .nextEpisode])
    }

    @Test
    func `last episode has no next episode button`() {
        var last = episode
        last.hasNextEpisode = false
        #expect(PlayerControlsPlan.overlayButtons(for: last) == [.startOver, .subtitles, .audio])
    }

    @Test
    func `a queued item shows Next, even during a movie or the last episode`() {
        var queuedMovie = movie
        queuedMovie.hasQueuedItems = true
        #expect(PlayerControlsPlan.overlayButtons(for: queuedMovie).last == .nextEpisode)

        var last = episode
        last.hasNextEpisode = false
        last.hasQueuedItems = true
        #expect(PlayerControlsPlan.overlayButtons(for: last) == [.startOver, .subtitles, .audio, .nextEpisode])

        var live = queuedMovie
        live.isLiveStream = true
        #expect(!PlayerControlsPlan.overlayButtons(for: live).contains(.nextEpisode))
    }

    @Test
    func `buttons need tracks`() {
        var noSubtitles = movie
        noSubtitles.hasSubtitleTracks = false
        #expect(PlayerControlsPlan.overlayButtons(for: noSubtitles) == [.startOver, .audio])
        #expect(PlayerControlsPlan.overlayButtons(for: PlayerContext()) == [.startOver])
    }

    @Test
    func `play from beginning comes first, for anything but live TV`() {
        #expect(PlayerControlsPlan.overlayButtons(for: movie).first == .startOver)
        #expect(PlayerControlsPlan.overlayButtons(for: episode).first == .startOver)

        var live = movie
        live.isLiveStream = true
        #expect(!PlayerControlsPlan.overlayButtons(for: live).contains(.startOver))
    }

    @Test
    func `a shuffled movie never gets next episode`() {
        var shuffled = movie
        shuffled.hasNextEpisode = true
        #expect(PlayerControlsPlan.overlayButtons(for: shuffled) == [.startOver, .subtitles, .audio])
    }

    @Test
    func `movie panel has no episodes tab`() {
        #expect(PlayerControlsPlan.panelTabs(for: movie) == [.audioAndSubtitles, .more])
    }

    @Test
    func `episode panel has all three tabs`() {
        #expect(PlayerControlsPlan.panelTabs(for: episode) == [.audioAndSubtitles, .episodes, .more])

        var last = episode
        last.hasNextEpisode = false
        #expect(PlayerControlsPlan.panelTabs(for: last) == [.audioAndSubtitles, .episodes, .more])
    }

    @Test
    func `episode without a queue has no episodes tab`() {
        var noQueue = episode
        noQueue.hasEpisodeQueue = false
        #expect(PlayerControlsPlan.panelTabs(for: noQueue) == [.audioAndSubtitles, .more])
    }

    @Test
    func `tracks tab needs at least one kind of track`() {
        let audioOnly = PlayerContext(hasAudioTracks: true)
        #expect(PlayerControlsPlan.panelTabs(for: audioOnly) == [.audioAndSubtitles, .more])
        #expect(PlayerControlsPlan.panelTabs(for: PlayerContext()) == [.more])
    }

    @Test
    func `tab titles`() {
        #expect(PlayerPanelTab.allCases.map(\.title) == ["Audio & Subtitles", "Episodes", "Quality", "More"])
    }

    @Test
    func `quality tab sits before More for videos the server can convert`() {
        var video = movie
        video.canChangeQuality = true
        #expect(PlayerControlsPlan.panelTabs(for: video) == [.audioAndSubtitles, .quality, .more])

        var episodeVideo = episode
        episodeVideo.canChangeQuality = true
        #expect(PlayerControlsPlan.panelTabs(for: episodeVideo) == [.audioAndSubtitles, .episodes, .quality, .more])

        var live = video
        live.isLiveStream = true
        #expect(!PlayerControlsPlan.panelTabs(for: live).contains(.quality))
    }

    @Test
    func `more holds speed, aspect fill and both offsets on MPV`() {
        #expect(PlayerControlsPlan.moreActions(for: movie) == [.playbackSpeed, .aspectFill, .audioOffset, .subtitleOffset])
    }

    @Test
    func `offsets need engine support and the matching tracks`() {
        var avKit = movie
        avKit.supportsOffsets = false
        #expect(PlayerControlsPlan.moreActions(for: avKit) == [.playbackSpeed, .aspectFill])

        var noSubtitles = movie
        noSubtitles.hasSubtitleTracks = false
        #expect(PlayerControlsPlan.moreActions(for: noSubtitles) == [.playbackSpeed, .aspectFill, .audioOffset])
    }

    @Test
    func `auto play and previous episode join More only when the settings ask for them`() {
        var episode = movie
        episode.isEpisode = true
        episode.hasEpisodeQueue = true
        episode.hasPreviousEpisode = true
        #expect(PlayerControlsPlan.moreActions(for: episode) == [.playbackSpeed, .aspectFill, .audioOffset, .subtitleOffset])

        episode.wantsAutoPlay = true
        episode.wantsPreviousEpisode = true
        #expect(
            PlayerControlsPlan.moreActions(for: episode)
                == [.playbackSpeed, .aspectFill, .audioOffset, .subtitleOffset, .autoPlay, .previousEpisode]
        )
    }

    @Test
    func `auto play needs an episode queue and previous episode needs one to go back to`() {
        var context = movie
        context.wantsAutoPlay = true
        context.wantsPreviousEpisode = true
        #expect(PlayerControlsPlan.moreActions(for: context) == [.playbackSpeed, .aspectFill, .audioOffset, .subtitleOffset])

        context.isEpisode = true
        context.hasEpisodeQueue = true
        #expect(PlayerControlsPlan.moreActions(for: context).last == .autoPlay)

        context.isLiveStream = true
        #expect(!PlayerControlsPlan.moreActions(for: context).contains(.autoPlay))
    }

    @Test
    func `live and remote playback drop speed and aspect fill`() {
        let live = PlayerContext(isLiveStream: true, isRemotePlayback: true)
        #expect(PlayerControlsPlan.moreActions(for: live) == [])
        #expect(PlayerControlsPlan.panelTabs(for: live) == [])
    }

    @Test
    func `paused overlay shows everything over the bottom gradient`() {
        let chrome = PlayerChrome.visibility(presentation: .controls, isScrubbing: false)
        #expect(chrome == PlayerChromeVisibility(
            showsControls: true, showsProgress: true, showsBottomGradient: true
        ))
    }

    @Test
    func `seeking and scrubbing show only the progress bar`() {
        let seeking = PlayerChrome.visibility(presentation: .progress, isScrubbing: false)
        let scrubbing = PlayerChrome.visibility(presentation: .controls, isScrubbing: true)
        let expected = PlayerChromeVisibility(
            showsControls: false, showsProgress: true, showsBottomGradient: true
        )
        #expect(seeking == expected)
        #expect(scrubbing == expected)
    }

    @Test
    func `hidden shows nothing and the panel keeps the bottom gradient`() {
        #expect(PlayerChrome.visibility(presentation: .hidden, isScrubbing: false) == PlayerChromeVisibility(
            showsControls: false, showsProgress: false, showsBottomGradient: false
        ))
        #expect(PlayerChrome.visibility(presentation: .panel, isScrubbing: false) == PlayerChromeVisibility(
            showsControls: false, showsProgress: false, showsBottomGradient: true
        ))
    }

    @Test
    func `progress refreshes at most twice a second`() {
        #expect(PlayerChrome.progressRefreshInterval >= 0.5)
    }
}
