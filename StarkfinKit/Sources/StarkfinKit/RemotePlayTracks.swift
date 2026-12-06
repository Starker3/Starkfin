//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// An audio and a subtitle index picked for one item; `nil` where nothing was picked. A subtitle index of -1 is Off.
public struct TrackPicks: Equatable, Sendable {

    public var audio: Int?
    public var subtitle: Int?

    public init(audio: Int? = nil, subtitle: Int? = nil) {
        self.audio = audio
        self.subtitle = subtitle
    }

    public var isEmpty: Bool {
        audio == nil && subtitle == nil
    }
}

/// The tracks a phone's Play sends (`AudioStreamIndex`, `SubtitleStreamIndex`, `MediaSourceId`; track selection
/// spec, rule 5; NER-996).
public enum RemotePlayTracks {

    /// The picks the first item plays with: only when the TV plays the item that was sent (not a series' next up),
    /// in the version the phone meant (the one it named, else the item's first). Indexes belong to one version, so
    /// anything else drops them, and the normal rules decide.
    public static func picks(
        audio: Int?,
        subtitle: Int?,
        sentMediaSourceID: String?,
        firstMediaSourceID: String?,
        playedMediaSourceID: String?,
        playsSentItem: Bool
    ) -> TrackPicks {
        guard playsSentItem,
              let meant = sentMediaSourceID ?? firstMediaSourceID,
              let played = playedMediaSourceID,
              HouseholdRules.sameID(meant, played)
        else { return TrackPicks() }

        return TrackPicks(
            audio: audio.flatMap { $0 >= 0 ? $0 : nil },
            subtitle: subtitle.flatMap { $0 >= -1 ? $0 : nil }
        )
    }

    /// The part of a phone's picks that counts as a viewer's pick: a kind that differs from the media source's server
    /// default. Jellyfin's web client always sends its item page's values, which are the defaults unless changed, and a
    /// default isn't a pick. Only these play as picks passed with the play (rules 1.1 and 2.1) and are remembered for
    /// the show (rule 4; ruling Q3b). A kind at its default falls through to the show memory, then to the automatic
    /// rule for the audio that plays, so a dub never gets the subtitle the server worked out for the original
    /// (rule 2.3). The kinds are decided independently; a source with no default subtitle has Off (-1) as its default.
    public static func viewerPicks(_ picks: TrackPicks, defaultAudio: Int?, defaultSubtitle: Int?) -> TrackPicks {
        TrackPicks(
            audio: picks.audio.flatMap { $0 != defaultAudio ? $0 : nil },
            subtitle: picks.subtitle.flatMap { $0 != (defaultSubtitle ?? -1) ? $0 : nil }
        )
    }
}
