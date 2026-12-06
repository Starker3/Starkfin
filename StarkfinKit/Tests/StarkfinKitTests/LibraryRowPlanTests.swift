//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct LibraryRowPlanTests {

    @Test
    func `tv shows get next up and series genres`() {
        #expect(LibraryRowPlan.make(collectionType: "tvshows") == LibraryRowPlan(showsNextUp: true, genreItemTypes: ["Series"]))
    }

    @Test
    func `movies have no next up`() {
        #expect(LibraryRowPlan.make(collectionType: "movies") == LibraryRowPlan(showsNextUp: false, genreItemTypes: ["Movie"]))
    }

    @Test
    func `other video libraries`() {
        #expect(LibraryRowPlan.make(collectionType: "homevideos") == LibraryRowPlan(showsNextUp: false, genreItemTypes: ["Video"]))
        #expect(LibraryRowPlan.make(collectionType: "musicvideos") == LibraryRowPlan(showsNextUp: false, genreItemTypes: ["MusicVideo"]))
    }

    @Test
    func `folders have no genre rows`() {
        #expect(LibraryRowPlan.make(collectionType: "folders") == LibraryRowPlan(showsNextUp: false, genreItemTypes: []))
        #expect(LibraryRowPlan.make(collectionType: nil) == LibraryRowPlan(showsNextUp: false, genreItemTypes: []))
    }

    @Test
    func `which libraries use the starkfin page`() {
        for type in ["movies", "tvshows", "homevideos", "musicvideos", "folders"] {
            #expect(LibraryRowPlan.usesStarkfinLibrary(collectionType: type))
        }
        #expect(LibraryRowPlan.usesStarkfinLibrary(collectionType: nil))
        #expect(!LibraryRowPlan.usesStarkfinLibrary(collectionType: "boxsets"))
        #expect(!LibraryRowPlan.usesStarkfinLibrary(collectionType: "livetv"))
        #expect(!LibraryRowPlan.usesStarkfinLibrary(collectionType: "playlists"))
    }
}
