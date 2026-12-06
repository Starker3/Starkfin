//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Player/StarkfinPlayerMapping.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Foundation
import JellyfinAPI
import StarkfinKit

extension TrackStream {

    /// The Apple TV player's mapping, for the remote's track lists (iOS part 4). Nil when the stream has no index (it
    /// can't be selected, and -1 would clash with "Off"). Use with `compactMap`, then name the tracks with
    /// `TrackLabels`.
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

    /// "English" for "eng" or "en", in the device's language; the server's name when the code is unknown; nothing for
    /// "undetermined" and "no linguistic content".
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
