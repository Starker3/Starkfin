//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What the player knows about the current item, as plain values (spec 5.5).
public struct PlayerContext: Equatable, Sendable {

    public var isEpisode: Bool
    public var isLiveStream: Bool
    public var hasAudioTracks: Bool
    public var hasSubtitleTracks: Bool
    /// The episode queue has a next episode.
    public var hasNextEpisode: Bool
    /// Something is queued with PlayNext/PlayLast, which "next" plays before the next episode.
    public var hasQueuedItems: Bool
    /// Playback has upstream's episode queue (the current season's episodes).
    public var hasEpisodeQueue: Bool
    /// The engine can shift audio and subtitles (MPV).
    public var supportsOffsets: Bool
    public var isRemotePlayback: Bool
    /// A video the server can send at a lower quality (not live TV, played on this TV).
    public var canChangeQuality: Bool
    /// The episode queue has a previous episode.
    public var hasPreviousEpisode: Bool
    /// Video Player settings put Auto Play among the bar or menu buttons (NER-902).
    public var wantsAutoPlay: Bool
    /// Video Player settings put Previous Item among the bar or menu buttons (NER-902).
    public var wantsPreviousEpisode: Bool

    public init(
        isEpisode: Bool = false,
        isLiveStream: Bool = false,
        hasAudioTracks: Bool = false,
        hasSubtitleTracks: Bool = false,
        hasNextEpisode: Bool = false,
        hasQueuedItems: Bool = false,
        hasEpisodeQueue: Bool = false,
        supportsOffsets: Bool = false,
        isRemotePlayback: Bool = false,
        canChangeQuality: Bool = false,
        hasPreviousEpisode: Bool = false,
        wantsAutoPlay: Bool = false,
        wantsPreviousEpisode: Bool = false
    ) {
        self.isEpisode = isEpisode
        self.isLiveStream = isLiveStream
        self.hasAudioTracks = hasAudioTracks
        self.hasSubtitleTracks = hasSubtitleTracks
        self.hasNextEpisode = hasNextEpisode
        self.hasQueuedItems = hasQueuedItems
        self.hasEpisodeQueue = hasEpisodeQueue
        self.supportsOffsets = supportsOffsets
        self.isRemotePlayback = isRemotePlayback
        self.canChangeQuality = canChangeQuality
        self.hasPreviousEpisode = hasPreviousEpisode
        self.wantsAutoPlay = wantsAutoPlay
        self.wantsPreviousEpisode = wantsPreviousEpisode
    }
}

/// The icon buttons in the paused overlay, in order.
public enum PlayerOverlayButton: String, CaseIterable, Sendable {

    /// Back to 0:00 and play (NER-1044), worded like the detail page's Play from beginning.
    case startOver
    case subtitles
    case audio
    case nextEpisode
}

/// The panel's tabs, in order.
public enum PlayerPanelTab: String, CaseIterable, Sendable {

    case audioAndSubtitles
    case episodes
    case quality
    case more

    public var title: String {
        switch self {
        case .audioAndSubtitles: "Audio & Subtitles"
        case .episodes: "Episodes"
        case .quality: "Quality"
        case .more: "More"
        }
    }
}

/// The controls on the panel's More tab, in order.
public enum PlayerMoreAction: String, CaseIterable, Sendable {

    case playbackSpeed
    case aspectFill
    case audioOffset
    case subtitleOffset
    /// Only when the settings ask for it (NER-902).
    case autoPlay
    /// Only when the settings ask for it (NER-902).
    case previousEpisode
}

public enum PlayerControlsPlan {

    /// Play from beginning for anything but live TV (NER-1044); Subtitles and Audio when the item has such tracks;
    /// Next Episode for episodes with a next one.
    public static func overlayButtons(for context: PlayerContext) -> [PlayerOverlayButton] {
        var buttons: [PlayerOverlayButton] = []

        if !context.isLiveStream {
            buttons.append(.startOver)
        }

        if context.hasSubtitleTracks {
            buttons.append(.subtitles)
        }
        if context.hasAudioTracks {
            buttons.append(.audio)
        }
        if !context.isLiveStream, context.hasQueuedItems || (context.isEpisode && context.hasNextEpisode) {
            buttons.append(.nextEpisode)
        }

        return buttons
    }

    /// Upstream's rules: no speed for live TV, no aspect fill when casting, offsets only on engines
    /// that support them and only for tracks the item has.
    public static func moreActions(for context: PlayerContext) -> [PlayerMoreAction] {
        var actions: [PlayerMoreAction] = []

        if !context.isLiveStream {
            actions.append(.playbackSpeed)
        }
        if !context.isRemotePlayback {
            actions.append(.aspectFill)
        }
        if context.supportsOffsets, context.hasAudioTracks {
            actions.append(.audioOffset)
        }
        if context.supportsOffsets, context.hasSubtitleTracks {
            actions.append(.subtitleOffset)
        }
        // Bar and menu buttons the overlay doesn't have room for (NER-902).
        if context.wantsAutoPlay, !context.isLiveStream, context.isEpisode, context.hasEpisodeQueue {
            actions.append(.autoPlay)
        }
        if context.wantsPreviousEpisode, !context.isLiveStream, context.hasPreviousEpisode {
            actions.append(.previousEpisode)
        }

        return actions
    }

    /// Audio & Subtitles when there are tracks to pick, Episodes for episodes with a queue, Quality for
    /// videos the server can convert, More when it has something in it.
    public static func panelTabs(for context: PlayerContext) -> [PlayerPanelTab] {
        var tabs: [PlayerPanelTab] = []

        if context.hasAudioTracks || context.hasSubtitleTracks {
            tabs.append(.audioAndSubtitles)
        }
        if context.isEpisode, context.hasEpisodeQueue {
            tabs.append(.episodes)
        }
        if context.canChangeQuality, !context.isLiveStream {
            tabs.append(.quality)
        }
        if !moreActions(for: context).isEmpty {
            tabs.append(.more)
        }

        return tabs
    }
}

/// Upstream's player presentation, as plain values.
public enum PlayerPresentation: Equatable, Sendable {

    /// Video only (Skip buttons may still show).
    case hidden
    /// Just the progress bar, after a seek.
    case progress
    /// The full overlay: paused, or opened with a click.
    case controls
    /// The swipe-down panel.
    case panel
}

public struct PlayerChromeVisibility: Equatable, Sendable {

    /// The title line and the icon buttons.
    public var showsControls: Bool
    public var showsProgress: Bool
    /// Everything sits at the bottom, so there is no top gradient.
    public var showsBottomGradient: Bool

    public init(showsControls: Bool, showsProgress: Bool, showsBottomGradient: Bool) {
        self.showsControls = showsControls
        self.showsProgress = showsProgress
        self.showsBottomGradient = showsBottomGradient
    }
}

public enum PlayerChrome {

    /// How often the progress bar and its labels follow playback: at most twice a second (A10X).
    public static let progressRefreshInterval: Double = 0.5

    /// Mirrors upstream's visible elements: scrubbing shows only the progress bar; the panel brings
    /// its own content over the bottom gradient.
    public static func visibility(presentation: PlayerPresentation, isScrubbing: Bool) -> PlayerChromeVisibility {
        if isScrubbing {
            return PlayerChromeVisibility(
                showsControls: false, showsProgress: true, showsBottomGradient: true
            )
        }

        switch presentation {
        case .hidden:
            return PlayerChromeVisibility(
                showsControls: false, showsProgress: false, showsBottomGradient: false
            )

        case .progress:
            return PlayerChromeVisibility(
                showsControls: false, showsProgress: true, showsBottomGradient: true
            )

        case .controls:
            return PlayerChromeVisibility(
                showsControls: true, showsProgress: true, showsBottomGradient: true
            )

        case .panel:
            return PlayerChromeVisibility(
                showsControls: false, showsProgress: false, showsBottomGradient: true
            )
        }
    }
}
