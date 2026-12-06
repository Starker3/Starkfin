//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct LibraryTabSectionTests {

    @Test
    func `titles and order`() {
        #expect(LibraryTabSection.allCases == [.forYou, .browse])
        #expect(LibraryTabSection.forYou.title == "For You")
        #expect(LibraryTabSection.browse.title == "Browse")
    }

    @Test
    func `stored values are stable`() {
        #expect(LibraryTabSection.forYou.rawValue == "forYou")
        #expect(LibraryTabSection.browse.rawValue == "browse")
        #expect(LibraryTabSection(rawValue: "grid") == nil)
        #expect(LibraryTabSection.initial == .forYou)
    }

    @Test
    func `storage key is per library`() {
        #expect(LibraryTabSection.storageKey(libraryID: "abc") == "starkfin.librarySection.abc")
        #expect(LibraryTabSection.storageKey(libraryID: "abc") != LibraryTabSection.storageKey(libraryID: "def"))
    }
}
