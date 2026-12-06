//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import SwiftUI

extension ImageResource {

    /// The logo beside the settings forms. Starkfin: its own mark on tvOS, upstream's Jellyfin logo elsewhere.
    static var formLogo: ImageResource {
        #if os(tvOS)
        .starkfinLogo
        #else
        // Starkfin for iOS: Starkfin's own mark too (iOS foundation plan, Task 2).
        .starkfinLogo
        #endif
    }
}
