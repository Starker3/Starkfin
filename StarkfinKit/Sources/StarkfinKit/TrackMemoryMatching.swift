//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Matching a remembered track into another episode (track selection spec, rule 4). Stream indexes belong to one
/// file, so a track is found again by what it is, never by its index.
public enum TrackMemoryMatching {

    /// What a remembered choice gives an episode: each kind's index, `nil` where that kind doesn't apply. A subtitle
    /// index of -1 is Off.
    public struct Selection: Equatable, Sendable {
        public var audio: Int?
        public var subtitle: Int?

        public init(audio: Int? = nil, subtitle: Int? = nil) {
            self.audio = audio
            self.subtitle = subtitle
        }
    }

    /// The remembered choice matched into an episode's streams. When the remembered audio isn't in the episode,
    /// neither part applies: the episode's own rules decide both, so a remembered "dub, subtitles off" can't leave
    /// the original language without subtitles (rule 4). A choice with no audio part applies its subtitle part alone.
    public static func selection(
        audio: TrackSelectionStream?,
        subtitle: TrackSelectionStream?,
        subtitlesOff: Bool,
        audioStreams: [TrackSelectionStream],
        subtitleStreams: [TrackSelectionStream],
        defaultAudioIndex: Int?,
        defaultSubtitleIndex: Int?
    ) -> Selection {
        var audioIndex: Int?

        if let audio {
            guard let matched = match(audio, in: audioStreams, defaultIndex: defaultAudioIndex) else { return Selection() }

            audioIndex = matched
        }

        let subtitleIndex = subtitlesOff ? -1 : subtitle.flatMap { match($0, in: subtitleStreams, defaultIndex: defaultSubtitleIndex) }

        return Selection(audio: audioIndex, subtitle: subtitleIndex)
    }

    /// The index of the stream in `candidates` that is `remembered` again, or `nil`.
    /// - Must: the same normalised language (an untagged track only matches an untagged one with the same title or
    ///   display title), the same forced flag, and never a hearing-impaired or commentary track unless the
    ///   remembered one was one.
    /// - Then, in order: title, display title, hearing-impaired flag, codec, channels, the same raw tag, the
    ///   server's default, the default flag, the file's order.
    public static func match(
        _ remembered: TrackSelectionStream,
        in candidates: [TrackSelectionStream],
        defaultIndex: Int?
    ) -> Int? {
        let language = remembered.languageCode

        let eligible = candidates.enumerated().filter { _, stream in
            guard stream.index >= 0,
                  stream.isForced == remembered.isForced,
                  remembered.isHearingImpaired || !stream.isHearingImpaired,
                  remembered.isCommentary || !stream.isCommentary
            else { return false }

            if let language {
                return stream.languageCode == language
            }

            return stream.languageCode == nil
                && (sameLabel(remembered.title, stream.title) || sameLabel(remembered.displayTitle, stream.displayTitle))
        }

        func rank(_ stream: TrackSelectionStream, offset: Int) -> [Int] {
            [
                sameLabel(remembered.title, stream.title) ? 0 : 1,
                sameLabel(remembered.displayTitle, stream.displayTitle) ? 0 : 1,
                remembered.isHearingImpaired == stream.isHearingImpaired ? 0 : 1,
                sameLabel(remembered.codec, stream.codec) ? 0 : 1,
                remembered.channels == stream.channels ? 0 : 1,
                sameLabel(remembered.language, stream.language) ? 0 : 1,
                stream.index == defaultIndex ? 0 : 1,
                stream.isDefault ? 0 : 1,
                offset,
            ]
        }

        return eligible
            .min { rank($0.element, offset: $0.offset).lexicographicallyPrecedes(rank($1.element, offset: $1.offset)) }?
            .element
            .index
    }

    private static func sameLabel(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs = lhs?.trimmingCharacters(in: .whitespacesAndNewlines), !lhs.isEmpty,
              let rhs = rhs?.trimmingCharacters(in: .whitespacesAndNewlines), !rhs.isEmpty
        else { return false }

        return lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }
}
