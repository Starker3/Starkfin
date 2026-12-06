//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinRequestMoreButton.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// "Request more seasons" on a series' page (NER-903; part 3 spec §4, R5): a round button in the action row on iPad
/// (regular width), an entry in "•••" on iPhone. Shown only when Seerr has seasons left to request
/// (`StarkfinSeriesSeerr.canRequestMore`). It opens the title's request page, which has the season picker.
struct StarkfinRequestMoreButton: View {

    static let title = "Request more seasons"
    static let systemImage = "rectangle.stack.badge.plus"

    @Router
    private var router

    let target: StarkfinRequestMoreTarget

    var body: some View {
        Button {
            router.route(to: target.route)
        } label: {
            Label(Self.title, systemImage: Self.systemImage)
                .labelStyle(StarkfinActionLabelStyle(shape: .circle))
        }
    }

    /// The series' TMDB id, for a series only.
    static func tmdbID(of item: BaseItemDto) -> Int? {
        guard item.type == .series else { return nil }

        let id = TMDBLibraryMatch.tmdbID(in: item.providerIDs)
        #if DEBUG
        // QA only (plan ruling P2): with the Seerr stub on, a series without a TMDB id (staging's test shows) stands in.
        if id == nil, StarkfinSeerrQAStub.isOn {
            return StarkfinSeerrQAStub.standInSeriesTMDBID
        }
        #endif
        return id
    }
}

/// What "Request more seasons" opens: the series' request page.
struct StarkfinRequestMoreTarget {

    let seerr: SeerrConnection
    let tmdbID: Int

    @MainActor
    var route: NavigationRoute {
        .starkfinRequestDetail(seerr: seerr, mediaType: .tv, tmdbID: tmdbID)
    }
}
