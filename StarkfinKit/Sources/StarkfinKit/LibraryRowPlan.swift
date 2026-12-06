//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Which For You rows a library gets, keyed by Jellyfin `CollectionType` raw value.
public struct LibraryRowPlan: Equatable, Sendable {

    /// Next Up only means something for TV libraries (it returns episodes).
    public let showsNextUp: Bool
    /// `BaseItemKind` raw values used for genre counts and genre rows. Empty means no genre rows.
    public let genreItemTypes: [String]

    public init(showsNextUp: Bool, genreItemTypes: [String]) {
        self.showsNextUp = showsNextUp
        self.genreItemTypes = genreItemTypes
    }

    public static func make(collectionType: String?) -> LibraryRowPlan {
        switch collectionType {
        case "tvshows":
            LibraryRowPlan(showsNextUp: true, genreItemTypes: ["Series"])
        case "movies":
            LibraryRowPlan(showsNextUp: false, genreItemTypes: ["Movie"])
        case "homevideos":
            LibraryRowPlan(showsNextUp: false, genreItemTypes: ["Video"])
        case "musicvideos":
            LibraryRowPlan(showsNextUp: false, genreItemTypes: ["MusicVideo"])
        default:
            LibraryRowPlan(showsNextUp: false, genreItemTypes: [])
        }
    }

    /// Libraries that open the Starkfin For You | Browse page. Collections and Live TV keep upstream views.
    public static func usesStarkfinLibrary(collectionType: String?) -> Bool {
        switch collectionType ?? "folders" {
        case "movies", "tvshows", "homevideos", "musicvideos", "folders":
            true
        default:
            false
        }
    }
}
