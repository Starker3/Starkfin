//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Requests/StarkfinRequestDetailRoute.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

@MainActor
extension NavigationRoute {

    /// The request detail page for a TMDB title that isn't in the library (spec 5.7).
    static func starkfinRequestDetail(
        seerr: SeerrConnection,
        mediaType: SeerrMediaType,
        tmdbID: Int
    ) -> NavigationRoute {
        let viewModel = StarkfinRequestDetailViewModel(seerr: seerr, mediaType: mediaType, tmdbID: tmdbID)

        return NavigationRoute(id: "seerr-\(mediaType.rawValue)-\(tmdbID)") {
            StarkfinRequestDetailView(viewModel: viewModel)
        }
    }
}
