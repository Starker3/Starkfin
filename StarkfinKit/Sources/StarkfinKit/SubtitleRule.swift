//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Jellyfin's subtitle modes (`SubtitlePlaybackMode`), by their raw values.
public enum SubtitleRuleMode: String, Equatable, Sendable, CaseIterable {
    case none = "None"
    case `default` = "Default"
    case smart = "Smart"
    case always = "Always"
    case onlyForced = "OnlyForced"
}

/// A port of Jellyfin 12.4's `MediaStreamSelector.GetDefaultSubtitleStreamIndex` (track selection spec, rule 2.3),
/// run on the device for the audio that will actually play, with three deliberate departures:
/// - languages are normalised on both sides (`TrackLanguage`), so "en" counts as English;
/// - in Smart, audio with no language counts as the preferred language, so it gets forced subtitles only;
/// - no match by prefix or loose title (`TrackLanguage`).
public enum SubtitleRule {

    /// The subtitle to turn on, or `nil` for none.
    /// - Parameters:
    ///   - subtitles: the source's subtitle streams, in the server's order.
    ///   - preferredLanguage: the account's subtitle language; `nil` or empty means any language, as in Jellyfin.
    ///   - audio: the audio stream that will play; `nil` when unknown, which counts as no language.
    public static func defaultSubtitleIndex(
        in subtitles: [TrackSelectionStream],
        mode: SubtitleRuleMode,
        preferredLanguage: String?,
        audio: TrackSelectionStream?
    ) -> Int? {
        guard mode != .none else { return nil }

        let preferred = TrackLanguage.code(preferredLanguage).map { [$0] } ?? []

        func matchesPreferred(_ stream: TrackSelectionStream) -> Bool {
            preferred.isEmpty || stream.languageCode.map(preferred.contains) == true
        }

        func isUndefined(_ stream: TrackSelectionStream) -> Bool {
            stream.languageCode == nil
        }

        // Jellyfin's order: external, default, full in a preferred language, forced in a preferred language,
        // forced with no language, forced. LINQ's OrderBy is stable, so ties keep the server's order.
        let sorted = stableSorted(subtitles) { stream in
            [
                stream.isExternal,
                stream.isDefault,
                !stream.isForced && matchesPreferred(stream),
                stream.isForced && matchesPreferred(stream),
                stream.isForced && isUndefined(stream),
                stream.isForced,
            ]
        }

        // Jellyfin's `BehaviorOnlyForced`: forced in a preferred language, else forced with no language.
        func onlyForced() -> TrackSelectionStream? {
            stableSorted(sorted.filter { $0.isForced && (matchesPreferred($0) || isUndefined($0)) }) { stream in
                [matchesPreferred(stream), isUndefined(stream)]
            }.first
        }

        let stream: TrackSelectionStream? = switch mode {
        case .none:
            nil

        case .default:
            sorted.first { $0.isExternal || $0.isDefault || $0.isForced }

        case .smart:
            // Departure: audio with no language counts as the preferred language.
            if let audioLanguage = audio?.languageCode, !preferred.contains(audioLanguage) {
                sorted.first(where: matchesPreferred)
            } else {
                onlyForced()
            }

        case .always:
            sorted.first { !$0.isForced && matchesPreferred($0) } ?? onlyForced()

        case .onlyForced:
            onlyForced()
        }

        return stream?.index
    }

    /// Sorts by each key in turn, `true` first, keeping the original order for ties.
    private static func stableSorted(
        _ streams: [TrackSelectionStream],
        by keys: (TrackSelectionStream) -> [Bool]
    ) -> [TrackSelectionStream] {
        streams.enumerated()
            .map { (offset: $0.offset, stream: $0.element, keys: keys($0.element).map { $0 ? 0 : 1 }) }
            .sorted { lhs, rhs in
                lhs.keys == rhs.keys ? lhs.offset < rhs.offset : lhs.keys.lexicographicallyPrecedes(rhs.keys)
            }
            .map(\.stream)
    }
}
