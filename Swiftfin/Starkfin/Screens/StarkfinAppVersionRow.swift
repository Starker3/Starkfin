//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The app's version and build number, "1.0 (1)", at the foot of Settings for every profile (App Store readiness C2).
/// Swiftfin's About page, which shows it upstream, isn't reachable in Starkfin.
struct StarkfinAppVersionRow: View {

    var body: some View {
        LabeledContent(
            L10n.version,
            value: "\(UIApplication.appVersion ?? .emptyDash) (\(UIApplication.bundleVersion ?? .emptyDash))"
        )
    }
}
