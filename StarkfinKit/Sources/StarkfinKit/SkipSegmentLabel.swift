//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The Skip button's title for a media segment (Intro Skipper on the server provides them).
public enum SkipSegmentLabel {

    /// Takes Jellyfin's `MediaSegmentType` raw value: "Intro" → "Skip Intro", "Outro" → "Skip Credits",
    /// anything else → "Skip".
    public static func title(segmentType: String) -> String {
        switch segmentType.lowercased() {
        case "intro": "Skip Intro"
        case "outro": "Skip Credits"
        default: "Skip"
        }
    }
}
