//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// "Request more seasons" on a series' library page (NER-903). The action row shows it only when
/// `StarkfinSeriesSeerr.canRequestMore` says Seerr has seasons left to request; it opens the title's request page,
/// which has the season picker.
struct StarkfinRequestMoreButton: View {

    @Router
    private var router

    let seerr: SeerrConnection
    let tmdbID: Int
    let isFocused: Bool

    var body: some View {
        Button {
            router.route(to: .starkfinRequestDetail(seerr: seerr, mediaType: .tv, tmdbID: tmdbID))
        } label: {
            Label("Request more seasons", systemImage: "rectangle.stack.badge.plus")
                .labelStyle(StarkfinActionLabelStyle(shape: .circle, isFocused: isFocused))
        }
        .accessibilityLabel("Request more seasons")
    }

    /// The series' TMDB id, for a series only.
    static func tmdbID(of item: BaseItemDto) -> Int? {
        guard item.type == .series else { return nil }

        let id = TMDBLibraryMatch.tmdbID(in: item.providerIDs)
        #if DEBUG
        // QA only (NER-986): with the Seerr stub on, a series without a TMDB id (staging's test shows) stands in.
        if id == nil, StarkfinSeerrQAStub.isOn {
            return StarkfinSeerrQAStub.standInSeriesTMDBID
        }
        #endif
        return id
    }
}
