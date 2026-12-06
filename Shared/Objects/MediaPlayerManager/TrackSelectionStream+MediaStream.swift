//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import JellyfinAPI
import StarkfinKit

extension TrackSelectionStream {

    /// Starkfin (Apple TV and iOS): a Jellyfin stream as the track rules read it (track selection spec, rules 2 and
    /// 4). `nil` without an index.
    init?(_ stream: MediaStream) {
        guard let index = stream.index else { return nil }

        self.init(
            index: index,
            language: stream.language,
            title: stream.title,
            displayTitle: stream.displayTitle,
            codec: stream.codec,
            channels: stream.channels,
            isDefault: stream.isDefault == true,
            isForced: stream.isForced == true,
            isExternal: stream.isExternal == true,
            isHearingImpaired: stream.isHearingImpaired == true
        )
    }
}
