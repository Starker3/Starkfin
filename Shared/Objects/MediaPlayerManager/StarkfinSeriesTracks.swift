//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import FactoryKit
import Foundation
import JellyfinAPI
import StarkfinKit // RemotePlayTracks and the show-memory rules

extension StoredValues.Keys.User {

    /// The audio and subtitle tracks this profile last picked in a series (NER-878).
    static func starkfinSeriesTracks(seriesID: String) -> StoredValues.Key<StarkfinSeriesTracks> {
        StoredValues.Keys.CurrentUserKey(seriesID, field: "starkfinSeriesTracks", default: StarkfinSeriesTracks())
    }
}

/// Starkfin (Apple TV and iOS): the audio and subtitle tracks a profile last picked in a series, stored on the device,
/// so every later episode starts with them, however it's started (owner rulings, 6 Nov and 26 Nov; NER-878,
/// NER-900). `MediaPlaybackContinuation` matches them with `TrackMemoryMatching` (track selection spec, rule 4): by
/// normalised language and forced flag, then title, SDH, codec and channels, never by stream index. When the
/// remembered audio isn't in an episode, neither part applies there, and nothing is stored. Only picks are stored
/// (`SeriesTrackMemoryRules`). Unlike upstream, it doesn't depend on the profile's Jellyfin "Remember audio/subtitle
/// selections" (owner, 26 Nov).
struct StarkfinSeriesTracks: Storable, Equatable {

    /// The picked audio stream, as it was in the episode it was picked in.
    var audio: MediaStream?
    /// The picked subtitle stream; `nil` with `subtitlesOff` when subtitles were turned off.
    var subtitle: MediaStream?
    var subtitlesOff = false

    private var memory: SeriesTrackMemory<MediaStream> {
        SeriesTrackMemory(audio: audio, subtitle: subtitle, subtitlesOff: subtitlesOff)
    }

    init() {}

    private init(_ memory: SeriesTrackMemory<MediaStream>) {
        self.audio = memory.audio
        self.subtitle = memory.subtitle
        self.subtitlesOff = memory.subtitlesOff
    }

    /// Stores what the viewer just picked in `item`: only the kinds picked (`pickedAudio`, `pickedSubtitle`), so
    /// picking audio keeps the series' remembered subtitles, and an episode's subtitle fallback isn't stored.
    @MainActor
    static func remember(_ item: MediaPlayerItem, pickedAudio: Bool, pickedSubtitle: Bool) {
        remember(
            item.baseItem,
            source: item.mediaSource,
            audioIndex: pickedAudio ? item.configuration.audioStreamIndex : nil,
            subtitleIndex: pickedSubtitle ? item.configuration.subtitleStreamIndex : nil
        )
    }

    /// Stores a pick for `episode` in `source`: from the player, or from the detail page's Playback menu before
    /// playing (track selection spec, rule 4). `nil` for a kind that wasn't picked; a subtitle index below 0 is Off.
    @MainActor
    static func remember(_ episode: BaseItemDto, source: MediaSourceInfo, audioIndex: Int?, subtitleIndex: Int?) {
        guard audioIndex != nil || subtitleIndex != nil,
              episode.type == .episode, let seriesID = episode.seriesID, !seriesID.isEmpty
        else { return }

        let streams = source.mediaStreams ?? []

        let audio: MediaStream? = audioIndex.flatMap { index in
            streams.first { $0.type == .audio && $0.index == index }
        }

        var subtitle: SeriesSubtitlePick<MediaStream>?
        if let subtitleIndex {
            if subtitleIndex < 0 {
                subtitle = .off
            } else if let stream = streams.first(where: { $0.type == .subtitle && $0.index == subtitleIndex }) {
                subtitle = .track(stream)
            }
        }

        let key = StoredValues.Keys.User.starkfinSeriesTracks(seriesID: seriesID)
        let updated = SeriesTrackMemoryRules.remembering(audio: audio, subtitle: subtitle, in: StoredValues[key].memory)
        StoredValues[key] = StarkfinSeriesTracks(updated)
    }

    /// The show's remembered tracks matched into `source`, for the detail page's Playback menu (rule 4). Each kind is
    /// `nil` where nothing applies.
    @MainActor
    static func rememberedSelection(for item: BaseItemDto, in source: MediaSourceInfo) -> (audio: Int?, subtitle: Int?) {
        continuation(for: item)?.selection(for: item, in: source) ?? (nil, nil)
    }

    /// The series' remembered choice for `item`, ready for `MediaPlaybackConfiguration.prepare`; `nil` when nothing
    /// is remembered, or `item` isn't an episode.
    @MainActor
    static func continuation(for item: BaseItemDto) -> MediaPlaybackContinuation? {
        guard item.type == .episode, let seriesID = item.seriesID, !seriesID.isEmpty else { return nil }

        let tracks = StoredValues[.User.starkfinSeriesTracks(seriesID: seriesID)]

        return MediaPlaybackContinuation(
            seriesID: seriesID,
            audio: tracks.audio,
            subtitle: tracks.subtitle,
            subtitlesOff: tracks.subtitlesOff
        )
    }
}

/// The tracks a phone's Play sends (`AudioStreamIndex`, `SubtitleStreamIndex`, `MediaSourceId`), for the first item
/// only (track selection spec, rule 5; NER-996). Both receivers (tvOS `starkfinPlaybackIntent`, the iOS socket
/// `playItem`) use it, so they can't drift apart.
@MainActor
enum StarkfinPhonePlay {

    /// The picks that apply to `item` and the media source they apply in; none unless `item` is the one sent and the
    /// version the phone meant is the one that plays (`RemotePlayTracks.picks`). Only the kinds that differ from the
    /// source's server default count (`RemotePlayTracks.viewerPicks`): jellyfin-web always sends its item page's
    /// values, so a kind at its default is left to the show memory and then the automatic rule (rules 1 and 2;
    /// ruling Q3b, applied to the play too).
    static func picks(
        for item: BaseItemDto,
        sentItemID: String,
        sentMediaSourceID: String?,
        audio: Int?,
        subtitle: Int?
    ) -> (picks: TrackPicks, source: MediaSourceInfo?) {
        let sources = item.mediaSources ?? []
        let source = sources.first { $0.id == sentMediaSourceID } ?? sources.first

        let sent = RemotePlayTracks.picks(
            audio: audio,
            subtitle: subtitle,
            sentMediaSourceID: sentMediaSourceID,
            firstMediaSourceID: sources.first?.id,
            playedMediaSourceID: source?.id,
            playsSentItem: item.id.map { HouseholdRules.sameID($0, sentItemID) } ?? false
        )

        let picks = RemotePlayTracks.viewerPicks(
            sent,
            defaultAudio: source?.defaultAudioStreamIndex,
            defaultSubtitle: source?.defaultSubtitleStreamIndex
        )

        return (picks, source)
    }

    /// The phone's picks as explicit picks passed with the play: they beat the show's memory and the profile's
    /// preferences in `MediaPlaybackConfiguration.prepare`, while a kind sent at its server default falls through to
    /// them (`picks`). Call after `selectMediaSource`, which clears tracks.
    static func select(
        in configuration: inout MediaPlaybackConfiguration,
        item: BaseItemDto,
        sentItemID: String,
        sentMediaSourceID: String?,
        audio: Int?,
        subtitle: Int?
    ) {
        let picks = picks(
            for: item,
            sentItemID: sentItemID,
            sentMediaSourceID: sentMediaSourceID,
            audio: audio,
            subtitle: subtitle
        ).picks

        configuration.selectTracks(audio: picks.audio, subtitle: picks.subtitle)
    }
}

@MainActor
extension UserSessionManager {

    /// A phone's Play counts as a viewer's pick for the show, like a pick in the Playback menu (rule 4): the kinds it
    /// sent that differ from the source's server default (`StarkfinPhonePlay.picks`), episodes only. Call it
    /// when playback of `intent` is being started, after every guard that can drop the Play: the memory belongs to the
    /// user that received the Play, so nothing is stored if the signed-in user changed since.
    func starkfinRememberPhonePicks(
        for intent: PlaybackIntent,
        sentItemID: String,
        sentMediaSourceID: String?,
        audio: Int?,
        subtitle: Int?,
        userSession: UserSession
    ) {
        guard currentSession === userSession else { return }

        let (picks, source) = StarkfinPhonePlay.picks(
            for: intent.item,
            sentItemID: sentItemID,
            sentMediaSourceID: sentMediaSourceID,
            audio: audio,
            subtitle: subtitle
        )

        guard let source else { return }

        StarkfinSeriesTracks.remember(intent.item, source: source, audioIndex: picks.audio, subtitleIndex: picks.subtitle)
    }
}
