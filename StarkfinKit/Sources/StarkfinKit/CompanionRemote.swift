//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The remote's controls (iOS part 4 spec §2).
public enum CompanionRemoteButton: Hashable, Sendable, CaseIterable {
    case playPause
    /// The position slider.
    case seek
    case skipBack
    case skipForward
    case previous
    case next
    case audio
    case subtitles
    case stop
    /// The volume slider and mute.
    case volume
}

/// What the remote and the "Playing on" bar show for the TV's title.
public struct CompanionRemoteState: Equatable, Sendable {

    public var title: PlayerTitle
    /// As Jellyfin reports it, within the title (`CompanionRemote.reportedPositionTicks`).
    public var positionTicks: Int
    /// `nil` when unknown (no slider then).
    public var runtimeTicks: Int?
    public var isPaused: Bool
    /// "12:34", as the player's.
    public var elapsed: String
    /// "-37:26"; `nil` without a runtime.
    public var remaining: String?
    public var audioOptions: [TrackOption]
    /// "Off" first.
    public var subtitleOptions: [TrackOption]
    public var volumeLevel: Int?
    public var isMuted: Bool
    public var buttons: Set<CompanionRemoteButton>
}

/// The remote's rules (iOS part 4 spec §2; plan rulings P12–P14).
public enum CompanionRemote {

    public static let skipBackSeconds = 10
    public static let skipForwardSeconds = 30
    public static let ticksPerSecond = 10_000_000

    /// The playstate command for the remote's Pause or Play (owner 22 Nov): `Pause` or `Unpause`, not the toggling
    /// `PlayPause`. The Apple TV drops a `PlayPause` while it restarts the stream (upstream's `togglePlayPause` needs a
    /// ready stream), but takes `Pause` then and starts the new stream paused; a toggle could also undo a state the
    /// phone hasn't read yet.
    public static func playstateCommand(pausing: Bool) -> String {
        pausing ? "Pause" : "Unpause"
    }

    /// `nil` when the TV plays nothing.
    public static func state(for session: CompanionSession, locale: Locale = .current) -> CompanionRemoteState? {
        guard let item = session.nowPlaying else { return nil }

        let playState = session.playState
        let position = reportedPositionTicks(session)
        let runtime = item.runtimeTicks.flatMap { $0 > 0 ? $0 : nil }
        let seconds = Double(position) / Double(ticksPerSecond)
        let subtitleIndex = playState.subtitleStreamIndex ?? TrackOptions.offIndex

        return CompanionRemoteState(
            title: PlayerTitleFormatter.title(
                kind: item.kind,
                name: item.name,
                seriesName: item.seriesName,
                seasonNumber: item.seasonNumber,
                episodeNumber: item.episodeNumber,
                year: item.year
            ),
            positionTicks: position,
            runtimeTicks: runtime,
            isPaused: playState.isPaused,
            elapsed: PlaybackTimeFormatter.elapsed(position: seconds),
            remaining: PlaybackTimeFormatter.remaining(
                position: seconds,
                runtime: runtime.map { Double($0) / Double(ticksPerSecond) }
            ),
            audioOptions: TrackOptions.audio(
                TrackLabels.audio(item.audioTracks, locale: locale),
                selectedIndex: playState.audioStreamIndex
            ),
            subtitleOptions: TrackOptions.subtitles(
                TrackLabels.subtitles(item.subtitleTracks, locale: locale),
                selectedIndex: subtitleIndex,
                isEnabled: subtitleIndex >= 0
            ),
            volumeLevel: playState.volumeLevel,
            isMuted: playState.isMuted,
            buttons: buttons(for: session)
        )
    }

    /// Play/pause and Stop always; the slider and skips with a runtime; previous and next for episodes; Audio with two
    /// or more tracks and Subtitles with any, when the TV takes them; volume when it takes `SetVolume`.
    public static func buttons(for session: CompanionSession) -> Set<CompanionRemoteButton> {
        guard let item = session.nowPlaying else { return [] }

        var buttons: Set<CompanionRemoteButton> = [.playPause, .stop]

        if (item.runtimeTicks ?? 0) > 0 {
            buttons.formUnion([.seek, .skipBack, .skipForward])
        }
        if item.kind == .episode {
            buttons.formUnion([.previous, .next])
        }
        if item.audioTracks.count >= 2, session.supportedCommands.contains("SetAudioStreamIndex") {
            buttons.insert(.audio)
        }
        if !item.subtitleTracks.isEmpty, session.supportedCommands.contains("SetSubtitleStreamIndex") {
            buttons.insert(.subtitles)
        }
        if session.supportedCommands.contains("SetVolume") {
            buttons.insert(.volume)
        }
        return buttons
    }

    /// The position Jellyfin reports, never below 0 or past the runtime (plan ruling P14, revised in Task 5's QA).
    /// Jellyfin runs a playing session's position on by itself between the TV's reports (`LastPlaybackCheckIn` stays
    /// put meanwhile), and the remote reads it every second, so it isn't run on here: that counted the time twice.
    public static func reportedPositionTicks(_ session: CompanionSession) -> Int {
        var position = max(0, session.playState.positionTicks ?? 0)

        if let runtime = session.nowPlaying?.runtimeTicks, runtime > 0 {
            position = min(position, runtime)
        }
        return position
    }

    /// "Ends at 9:42 PM" for the title the TV plays (NER-1061), worked out as the player's own (`EndsAtFormatter`): the
    /// runtime left from the reported position, added to `now`. Paused, it's worked out the same way, so it moves
    /// later with the clock, as the Apple TV player's does. `nil` when Jellyfin hasn't reported a position or the title
    /// has no runtime. Jellyfin's session state carries no playback rate, so the time left is at normal speed.
    /// While the slider is dragged, `draggedToTicks` stands in for the reported position, as the Apple TV player's
    /// label follows its scrub position.
    public static func endsAtLabel(
        for session: CompanionSession,
        now: Date,
        draggedToTicks: Int? = nil,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String? {
        guard session.nowPlaying != nil, session.playState.positionTicks != nil else { return nil }

        var position = reportedPositionTicks(session)
        if let draggedToTicks {
            position = max(0, draggedToTicks)
            if let runtime = session.nowPlaying?.runtimeTicks, runtime > 0 {
                position = min(position, runtime)
            }
        }
        return EndsAtFormatter.label(
            now: now,
            runtimeTicks: session.nowPlaying?.runtimeTicks,
            playbackPositionTicks: position,
            locale: locale,
            timeZone: timeZone
        )
    }

    /// Back 10 s or forward 30 s from `position`, within the title.
    public static func seekTarget(fromTicks position: Int, bySeconds seconds: Int, runtimeTicks: Int?) -> Int {
        let target = max(0, position + seconds * ticksPerSecond)
        guard let runtimeTicks, runtimeTicks > 0 else { return target }

        return min(target, runtimeTicks)
    }
}
