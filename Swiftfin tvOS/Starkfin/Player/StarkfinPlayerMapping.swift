//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

// Maps upstream player state to StarkfinKit's plain values (StarkfinKit has no JellyfinAPI or SwiftUI).

@MainActor
extension PlayerContext {

    init(mediaSession: MediaSession) {
        let playbackItem = mediaSession.playbackItem

        let settingsButtons = StarkfinSettingsButtons.current

        // The last item of a remote PlayNow's list: nothing plays next, so there's no Next button (NER-995).
        let isAtEndOfList = StarkfinPlayQueue.shared.isAtEndOfList(for: mediaSession)

        self.init(
            isEpisode: mediaSession.item.type == .episode,
            isLiveStream: mediaSession.item.isLiveStream,
            hasAudioTracks: playbackItem?.audioStreams.isNotEmpty == true,
            hasSubtitleTracks: playbackItem?.subtitleStreams.isNotEmpty == true,
            hasNextEpisode: mediaSession.queue?.nextItem != nil && !isAtEndOfList,
            hasQueuedItems: StarkfinPlayQueue.shared.takesOverAdvance(for: mediaSession, isAutomatic: false) && !isAtEndOfList,
            hasEpisodeQueue: mediaSession.queue is EpisodeMediaPlayerQueue,
            supportsOffsets: playbackItem != nil && mediaSession.player is MediaPlayerOffsetProviding,
            isRemotePlayback: mediaSession.isRemotePlayback,
            canChangeQuality: playbackItem?.baseItem.mediaType == .video && !mediaSession.isRemotePlayback,
            hasPreviousEpisode: mediaSession.queue?.previousItem != nil,
            wantsAutoPlay: settingsButtons.contains(.autoPlay),
            wantsPreviousEpisode: settingsButtons.contains(.playPreviousItem)
        )
    }

    /// The panel's context. `playbackItem` is down while a stream loads (an item's first, the next item's,
    /// or a reload) until the server has answered for it, which on a slow start can take seconds (a bitrate
    /// test, then PlaybackInfo). The tracks come from the intent's media source meanwhile (the same source,
    /// read the way `MediaPlayerItem` reads it), so the panel opens straight away (NER-845) and keeps its tabs
    /// through a reload (NER-807). Without a source in hand yet there are no track tabs until it arrives.
    /// `nil` once the stream has failed or stopped.
    init?(panelFor mediaSession: MediaSession) {
        self.init(mediaSession: mediaSession)

        guard mediaSession.playbackItem == nil else { return }
        guard mediaSession.starkfinIsStartingStream else { return nil }

        let streams = mediaSession.intent.mediaSource?.mediaStreams ?? []

        hasAudioTracks = streams.contains { $0.type == .audio && $0.isExternal != true }
        hasSubtitleTracks = streams.contains { $0.type == .subtitle && $0.deliveryMethod != .drop }
        supportsOffsets = mediaSession.player is MediaPlayerOffsetProviding
        canChangeQuality = mediaSession.item.mediaType == .video && !mediaSession.isRemotePlayback
    }
}

extension PlayerPresentation {

    init(_ presentation: VideoPlayer.ViewState.Presentation) {
        switch presentation {
        case .hidden:
            self = .hidden
        case .progress:
            self = .progress
        case .controls:
            self = .controls
        case .supplement:
            self = .panel
        }
    }
}

@MainActor
extension PlayerChrome {

    /// What the overlay shows right now. Reads only `presentation` and `isScrubbing`, not upstream's
    /// `visibleElements`, which also reads the playback position (for Skip) and would redraw the
    /// overlay on every player time update.
    static func visibility(for viewState: VideoPlayer.ViewState) -> PlayerChromeVisibility {
        visibility(presentation: PlayerPresentation(viewState.presentation), isScrubbing: viewState.isScrubbing)
    }
}

extension PlayerTitle {

    init(item: BaseItemDto) {
        self = PlayerTitleFormatter.title(
            kind: HeroMetadata(item: item).kind,
            name: item.name,
            seriesName: item.seriesName,
            seasonNumber: item.parentIndexNumber,
            episodeNumber: item.indexNumber,
            year: item.productionYear
        )
    }
}

extension TrackStream {

    /// Nil when the stream has no index (it can't be selected, and -1 would clash with "Off").
    /// Use with `compactMap`, then name the tracks with `TrackLabels`.
    init?(stream: MediaStream) {
        guard let index = stream.index else { return nil }

        self.init(
            index: index,
            language: Self.languageName(stream),
            title: stream.title,
            channelLayout: stream.channelLayout,
            channels: stream.channels,
            codec: stream.codec,
            isDefault: stream.isDefault == true,
            isForced: stream.isForced == true,
            isHearingImpaired: stream.isHearingImpaired == true,
            isAudioDescription: stream.type == .audio && stream.hasAudioDescriptionLabel
        )
    }

    /// "English" for "eng" or "en", in the device's language; the server's name when the code is
    /// unknown; nothing for "undetermined" and "no linguistic content".
    private static func languageName(_ stream: MediaStream) -> String? {
        guard let code = stream.language?.trimmingCharacters(in: .whitespaces), code.isNotEmpty,
              !["und", "zxx", "mis", "mul"].contains(code.lowercased())
        else { return nil }

        let language = Locale.Language(identifier: code).languageCode
        let normalized = language?.identifier(.alpha2) ?? language?.identifier ?? code

        return Locale.current.localizedString(forLanguageCode: normalized)
            ?? Locale.current.localizedString(forLanguageCode: code)
            ?? stream.localizedLanguage
    }
}

/// Settings > Video Player's bar and menu buttons together (NER-902), counting only a list someone has
/// changed: upstream's default bar already holds Auto Play and Play previous item, and those shouldn't
/// reach every profile (kids' included) unasked (owner ruling, 2026-11-07).
///
/// Read once and kept, then updated when either list changes. The panel's tabs are rebuilt on every
/// position update while the controls are hidden (Skip Intro / Skip Credits depend on the position), and
/// each read of these keys makes a new key that registers its default with `UserDefaults`. Reading them
/// there kept the main thread busy, so mpv's position updates queued up and the position fell behind the
/// picture (NER-916).
@MainActor
private enum StarkfinSettingsButtons {

    private static var cached: Set<VideoPlayerActionButton>?
    private static var updates: Task<Void, Never>?

    static var current: Set<VideoPlayerActionButton> {
        if let cached {
            return cached
        }

        let value = buttons(bar: Defaults[.VideoPlayer.barActionButtons], menu: Defaults[.VideoPlayer.menuActionButtons])
        cached = value

        if updates == nil {
            updates = Task { @MainActor in
                for await (bar, menu) in Defaults.updates(.VideoPlayer.barActionButtons, .VideoPlayer.menuActionButtons, initial: false) {
                    cached = buttons(bar: bar, menu: menu)
                }
            }
        }

        return value
    }

    private static func buttons(bar: [VideoPlayerActionButton], menu: [VideoPlayerActionButton]) -> Set<VideoPlayerActionButton> {
        Set(
            (bar == VideoPlayerActionButton.defaultBarActionButtons ? [] : bar)
                + (menu == VideoPlayerActionButton.defaultMenuActionButtons ? [] : menu)
        )
    }
}
