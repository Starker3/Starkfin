//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// An audio or subtitle stream as the track rules read it (track selection spec, rules 2 and 4): the fields of
/// Jellyfin's `MediaStream` they use. The app maps `MediaStream` to it (`TrackSelectionStream(_:)` in `Shared/`).
public struct TrackSelectionStream: Equatable, Sendable {

    /// Jellyfin's stream index.
    public var index: Int
    /// The raw tag, e.g. "eng", "en", "pt-BR", "und".
    public var language: String?
    public var title: String?
    public var displayTitle: String?
    public var codec: String?
    public var channels: Int?
    public var isDefault: Bool
    public var isForced: Bool
    public var isExternal: Bool
    public var isHearingImpaired: Bool

    public init(
        index: Int,
        language: String? = nil,
        title: String? = nil,
        displayTitle: String? = nil,
        codec: String? = nil,
        channels: Int? = nil,
        isDefault: Bool = false,
        isForced: Bool = false,
        isExternal: Bool = false,
        isHearingImpaired: Bool = false
    ) {
        self.index = index
        self.language = language
        self.title = title
        self.displayTitle = displayTitle
        self.codec = codec
        self.channels = channels
        self.isDefault = isDefault
        self.isForced = isForced
        self.isExternal = isExternal
        self.isHearingImpaired = isHearingImpaired
    }

    /// The normalised language (`TrackLanguage.code(tag:title:)`); `nil` when the stream names none.
    public var languageCode: String? {
        TrackLanguage.code(tag: language, title: title)
    }

    /// "Commentary" as a whole word in the title. Jellyfin has no commentary flag.
    public var isCommentary: Bool {
        [title, displayTitle].contains { text in
            text?.range(of: #"\bcommentary\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}
