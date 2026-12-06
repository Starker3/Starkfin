//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Who decides the automatic subtitle on the Apple TV and iPhone (track selection spec, rules 2.3 and 3).
public enum AutomaticSubtitleSource: Equatable, Sendable {

    /// The account's subtitle mode and language through `SubtitleRule`, for the audio that will play. Apple's
    /// caption setting is ignored.
    case account
    /// Apple's caption setting, as before the spec. Under Automatic, the server's default subtitle stands: it was
    /// worked out for the audio that will play.
    case appleSetting
    /// Apple's caption setting, but under Automatic, `SubtitleRule`'s answer for the audio that will play replaces
    /// the server's default, which was worked out for other audio.
    case appleSettingWithAccountRule

    /// - Parameters:
    ///   - modeSetInStarkfin: the user's "set in Starkfin" marker (`SubtitleModeMarker`).
    ///   - accountKnown: the device has the account's configuration.
    ///   - chosenAudioIsServerDefault: the audio that will play is the media source's `DefaultAudioStreamIndex`.
    public static func choose(modeSetInStarkfin: Bool, accountKnown: Bool, chosenAudioIsServerDefault: Bool) -> Self {
        guard accountKnown else { return .appleSetting }

        if modeSetInStarkfin {
            return .account
        }

        return chosenAudioIsServerDefault ? .appleSetting : .appleSettingWithAccountRule
    }
}
