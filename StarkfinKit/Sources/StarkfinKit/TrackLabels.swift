//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One audio or subtitle stream as plain values, mapped from Jellyfin's `MediaStream` by the app.
public struct TrackStream: Equatable, Sendable {

    /// Jellyfin's stream index.
    public var index: Int
    /// The language's display name, e.g. "English" (not the ISO code).
    public var language: String?
    public var title: String?
    /// Jellyfin's layout, e.g. "stereo", "5.1(side)", "7.1".
    public var channelLayout: String?
    public var channels: Int?
    /// Jellyfin's codec, e.g. "eac3", "subrip".
    public var codec: String?
    public var isDefault: Bool
    public var isForced: Bool
    public var isHearingImpaired: Bool
    public var isCommentary: Bool
    public var isAudioDescription: Bool

    public init(
        index: Int,
        language: String? = nil,
        title: String? = nil,
        channelLayout: String? = nil,
        channels: Int? = nil,
        codec: String? = nil,
        isDefault: Bool = false,
        isForced: Bool = false,
        isHearingImpaired: Bool = false,
        isCommentary: Bool = false,
        isAudioDescription: Bool = false
    ) {
        self.index = index
        self.language = language
        self.title = title
        self.channelLayout = channelLayout
        self.channels = channels
        self.codec = codec
        self.isDefault = isDefault
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isCommentary = isCommentary
        self.isAudioDescription = isAudioDescription
    }
}

/// Plain track names for every menu that lists tracks (NER-1064, the same on every app): the language alone
/// ("English"), with a qualifier in brackets only when it says something: "(SDH)", "(Forced)", "(Commentary)",
/// "(Audio Description)". The codec or format ("SubRip", "Dolby Digital+") is never shown, nor "Default".
///
/// When two names are the same, each track's own title is added after " · " if it's unique and says something
/// ("English · Signs & Songs"; a title that only names a format doesn't count, and a qualifier the label already
/// carries is taken out of it). Then, for audio, where the group's channel layouts differ, every track in it shows its
/// layout after " · ", stereo included ("English · 5.1", "English · Stereo"). Then a number, on the language, before
/// the rest ("English 1 · 5.1", "English 2 · 5.1").
/// "(Forced)" always shows; "(SDH)" only when it tells same-named tracks apart.
/// A track with no language uses its title when that says something, else "Unknown".
public enum TrackLabels {

    private static let separator = HeroMetadataFormatter.separator

    /// What a track with no language and no useful title is called.
    static let unknownName = "Unknown"

    /// Words that name a codec, container or layout, or a flag shown another way. A title made only of these (and
    /// numbers) says nothing a viewer can use.
    private static let formatWords: Set<String> = [
        "ac3", "eac3", "e", "aac", "he", "lc", "dts", "hd", "ma", "x", "es", "truehd", "atmos", "flac", "alac", "opus",
        "vorbis", "mp3", "mp2", "pcm", "lpcm", "dolby", "digital", "plus", "surround", "stereo", "mono", "default",
        "srt", "subrip", "ass", "ssa", "pgs", "pgssub", "hdmv", "vobsub", "dvdsub", "dvbsub", "dvb", "dvd", "webvtt",
        "vtt", "text", "mov", "subtitle", "subtitles", "sub", "subs", "audio", "stream", "track", "kbps", "khz", "bit",
        "ch", "channel", "channels", "side", "back", "lfe", "dub",
    ]

    private static let commentaryPattern = #"\bcommentary\b"#
    private static let audioDescriptionPattern = #"\baudio[ -]?description\b|\bdescribed\b|\bAD\b"#
    private static let hearingImpairedPattern = #"\b(SDH|CC)\b|hearing[ -]?impaired"#
    private static let forcedPattern = #"\bforced\b"#

    /// A track's name before collisions, and what it can add to tell itself apart.
    private struct Draft {
        /// The language as shown, else the title or "Unknown".
        var base: String?
        /// Qualifiers always shown: "Forced", "Commentary", "Audio Description".
        var kinds: [String] = []
        /// The stream's own title, when it says more than the language and without the qualifiers the label shows.
        var extraTitle: String?
        /// The language as shown; `nil` when the title stands in for it.
        var language: String?
        /// "5.1", "Stereo"…, added only to tell same-named audio tracks apart.
        var layout: String?
        /// A hearing-impaired subtitle track. "(SDH)" is added only to tell it from a same-named track.
        var isSDH = false
        /// Added by the collision steps.
        var showsSDH = false
        var titleSuffix: String?
        var layoutSuffix: String?
        var number: Int?

        /// The qualifiers as shown, in brackets.
        var qualifiers: String {
            var shown = kinds
            if showsSDH {
                shown.insert("SDH", at: 0)
            }
            return shown.isEmpty ? "" : " (\(shown.joined(separator: ", ")))"
        }

        /// The name: the language, its number, the qualifiers, then the title and the layout after " · ".
        var label: String? {
            guard let base else { return nil }

            var label = base
            if let number {
                label += " \(number)"
            }
            label += qualifiers
            if let titleSuffix {
                label += TrackLabels.separator + titleSuffix
            }
            if let layoutSuffix {
                label += TrackLabels.separator + layoutSuffix
            }
            return label
        }
    }

    public static func audio(_ streams: [TrackStream], locale: Locale = .current) -> [TrackChoice] {
        disambiguate(streams) { stream in
            var draft = draft(for: stream, locale: locale)
            guard draft.base != nil else { return draft }

            let commentary = kind("Commentary", flag: stream.isCommentary, pattern: commentaryPattern, stream: stream, draft: draft)
            let description = kind(
                "Audio Description",
                flag: stream.isAudioDescription,
                pattern: audioDescriptionPattern,
                stream: stream,
                draft: draft,
                readsTitle: false
            )
            draft.kinds = [commentary, description].compactMap(\.self)
            draft.layout = layoutName(layout: stream.channelLayout, channels: stream.channels)
            return finish(draft, stream: stream, shownPatterns: [
                commentary.map { _ in commentaryPattern },
                description.map { _ in audioDescriptionPattern },
            ])
        }
    }

    public static func subtitles(_ streams: [TrackStream], locale: Locale = .current) -> [TrackChoice] {
        disambiguate(streams) { stream in
            var draft = draft(for: stream, locale: locale)
            guard draft.base != nil else { return draft }

            // Forced always shows; SDH only where it tells tracks apart (`disambiguate`).
            draft.isSDH = kind("SDH", flag: stream.isHearingImpaired, pattern: hearingImpairedPattern, stream: stream, draft: draft) != nil
            let forced = kind("Forced", flag: stream.isForced, pattern: forcedPattern, stream: stream, draft: draft)
            draft.kinds = [forced].compactMap(\.self)
            return finish(draft, stream: stream, shownPatterns: [
                draft.isSDH ? hearingImpairedPattern : nil,
                forced.map { _ in forcedPattern },
            ])
        }
    }

    // MARK: - Parts

    /// The language (capitalised for `locale`), else the title when it says something, else "Unknown".
    private static func draft(for stream: TrackStream, locale: Locale) -> Draft {
        let title = nonBlank(stream.title)

        if let language = nonBlank(stream.language)?.capitalized(with: locale) {
            return Draft(base: language, language: language)
        }
        return Draft(base: title.flatMap { isFormatOnly($0) ? nil : $0 } ?? unknownName)
    }

    /// Sets the title a track can add to tell itself apart: the stream's own title when it says more than the
    /// language, less the qualifiers the name already shows.
    private static func finish(_ draft: Draft, stream: TrackStream, shownPatterns: [String?]) -> Draft {
        var draft = draft
        guard let language = draft.language, let title = nonBlank(stream.title), saysMore(title, than: language) else {
            return draft
        }

        var shown = title
        for pattern in shownPatterns.compactMap(\.self) {
            shown = shown.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        // What the qualifiers leave behind: empty brackets, spare spaces and joining dashes.
        shown = shown.replacingOccurrences(of: #"[(\[{]\s*[)\]}]"#, with: " ", options: .regularExpression)
        shown = shown.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        shown = shown.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—·:,;|/")))

        draft.extraTitle = shown.isEmpty ? nil : shown
        return draft
    }

    /// A qualifier such as "SDH". With a language, the flag or the title's words name it. Without
    /// one the title is the label, so only the flag counts, and not when the title already says it.
    private static func kind(
        _ name: String,
        flag: Bool,
        pattern: String,
        stream: TrackStream,
        draft: Draft,
        readsTitle: Bool = true
    ) -> String? {
        let titleSaysSo = matches(stream.title, pattern)

        // Without a language the title is the label (unless it said nothing and "Unknown" stands in), so only the flag
        // counts, and not when the title already says it.
        if draft.language == nil, draft.base != unknownName {
            return flag && !titleSaysSo ? name : nil
        }
        return flag || (readsTitle && titleSaysSo) ? name : nil
    }

    /// Whether a title says more than the language and the kinds already in the label
    /// ("English [SDH]" doesn't; "British (SDH)" and "Signs & Songs" do).
    private static func saysMore(_ title: String, than language: String) -> Bool {
        var rest = title.replacingOccurrences(of: language, with: " ", options: .caseInsensitive)
        for pattern in [commentaryPattern, audioDescriptionPattern, hearingImpairedPattern, forcedPattern] {
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return rest.contains { $0.isLetter || $0.isNumber } && !isFormatOnly(rest)
    }

    /// Whether a title is only codec, format or layout words and numbers ("SubRip", "Dolby Digital+ - Stereo").
    static func isFormatOnly(_ title: String) -> Bool {
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)

        return words.allSatisfy { word in
            formatWords.contains(word) || word.allSatisfy(\.isNumber)
        }
    }

    private static func kindSuffix(_ kinds: [String?]) -> String {
        let kinds = kinds.compactMap(\.self)
        return kinds.isEmpty ? "" : " (\(kinds.joined(separator: ", ")))"
    }

    /// The channel layout as named when it tells tracks apart: "Mono", "Stereo", "5.1", "7.1"; `nil` when unknown.
    static func layoutName(layout: String?, channels: Int?) -> String? {
        if let layout = nonBlank(layout)?.lowercased() {
            if let range = layout.range(of: #"^\d+\.\d"#, options: .regularExpression) {
                let value = String(layout[range])
                switch value {
                case "1.0": return "Mono"
                case "2.0": return "Stereo"
                default: return value
                }
            }
            if layout == "mono" {
                return "Mono"
            }
            if layout == "stereo" {
                return "Stereo"
            }
        }

        switch channels {
        case 1: return "Mono"
        case 2: return "Stereo"
        case 6: return "5.1"
        case 8: return "7.1"
        default: return nil
        }
    }

    // MARK: - Collisions

    private static func disambiguate(_ streams: [TrackStream], draft: (TrackStream) -> Draft) -> [TrackChoice] {
        var drafts = streams.map(draft)

        // 0. "(SDH)", where the group has both an SDH track and one that isn't.
        for group in collisions(in: drafts) {
            guard Set(group.map { drafts[$0].isSDH }).count > 1 else { continue }

            for position in group where drafts[position].isSDH {
                drafts[position].showsSDH = true
            }
        }

        // 1. The tracks' own titles ("Signs & Songs", "Full"), where a title is unique in its group.
        for group in collisions(in: drafts) {
            let titles = group.map { drafts[$0].extraTitle?.lowercased() }
            for position in group {
                guard let title = drafts[position].extraTitle,
                      titles.count(where: { $0 == title.lowercased() }) == 1
                else { continue }

                drafts[position].titleSuffix = title
            }
        }

        // 2. The layout (audio), only where the group's layouts differ: then each track in it names its own.
        for group in collisions(in: drafts) {
            let layouts = group.map { drafts[$0].layout }
            guard Set(layouts).count > 1 else { continue }

            for position in group {
                drafts[position].layoutSuffix = drafts[position].layout
            }
        }

        // 3. Still the same: number them all, on the language: "English 1", "English 2".
        for group in collisions(in: drafts) {
            for (number, position) in group.enumerated() {
                drafts[position].number = number + 1
            }
        }

        return zip(streams, drafts).map { TrackChoice(index: $0.index, title: $1.label) }
    }

    /// Positions that share a label, per label, in track order.
    private static func collisions(in drafts: [Draft]) -> [[Int]] {
        var groups: [String: [Int]] = [:]
        var order: [String] = []
        for (position, draft) in drafts.enumerated() {
            guard let label = draft.label else { continue }

            if groups[label] == nil {
                order.append(label)
            }
            groups[label, default: []].append(position)
        }
        return order.compactMap { groups[$0] }.filter { $0.count > 1 }
    }

    // MARK: - Helpers

    private static func matches(_ text: String?, _ pattern: String) -> Bool {
        guard let text else { return false }

        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }

        return trimmed
    }
}
