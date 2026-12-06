//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct ShellTabUpdateTests {

    private let fallback = ["profile", "home", "search", "media", "settings"]
    private let loaded = ["profile", "home", "search", "library-a", "library-b", "settings"]
    private let withRequests = ["profile", "home", "search", "library-a", "library-b", "requests", "settings"]

    @Test
    func `adding tabs is fine while the shell is quiet`() {
        #expect(ShellTabUpdate.canApply(
            currentTabIDs: loaded,
            newTabIDs: withRequests,
            selectedTabID: "home",
            pushedTabIDs: [],
            isPresenting: false
        ))
    }

    @Test
    func `adding tabs is fine while another tab has a page pushed`() {
        #expect(ShellTabUpdate.canApply(
            currentTabIDs: loaded,
            newTabIDs: withRequests,
            selectedTabID: "home",
            pushedTabIDs: ["home", "library-a"],
            isPresenting: false
        ))
    }

    // Requests joins after the libraries are shown (NER-864), so the viewer may already be on a pushed page.
    @Test
    func `Requests joins while the selected tab has a page pushed`() {
        #expect(ShellTabUpdate.canApply(
            currentTabIDs: loaded,
            newTabIDs: withRequests,
            selectedTabID: "library-a",
            pushedTabIDs: ["library-a"],
            isPresenting: false
        ))
    }

    @Test
    func `nothing changes while something is presented`() {
        #expect(!ShellTabUpdate.canApply(
            currentTabIDs: loaded,
            newTabIDs: withRequests,
            selectedTabID: "home",
            pushedTabIDs: [],
            isPresenting: true
        ))
        #expect(!ShellTabUpdate.canApply(
            currentTabIDs: fallback,
            newTabIDs: loaded,
            selectedTabID: "home",
            pushedTabIDs: [],
            isPresenting: true
        ))
    }

    @Test
    func `the Media fallback goes once it is neither selected nor pushed`() {
        #expect(ShellTabUpdate.canApply(
            currentTabIDs: fallback,
            newTabIDs: loaded,
            selectedTabID: "home",
            pushedTabIDs: ["home"],
            isPresenting: false
        ))
    }

    @Test
    func `a selected tab that would go waits`() {
        #expect(!ShellTabUpdate.canApply(
            currentTabIDs: fallback,
            newTabIDs: loaded,
            selectedTabID: "media",
            pushedTabIDs: [],
            isPresenting: false
        ))
    }

    @Test
    func `a tab that would go with pages pushed waits`() {
        #expect(!ShellTabUpdate.canApply(
            currentTabIDs: fallback,
            newTabIDs: loaded,
            selectedTabID: "home",
            pushedTabIDs: ["media"],
            isPresenting: false
        ))
        #expect(!ShellTabUpdate.canApply(
            currentTabIDs: withRequests,
            newTabIDs: loaded,
            selectedTabID: "home",
            pushedTabIDs: ["requests"],
            isPresenting: false
        ))
    }

    @Test
    func `an unchanged list with no selection is allowed`() {
        #expect(ShellTabUpdate.canApply(
            currentTabIDs: loaded,
            newTabIDs: loaded,
            selectedTabID: nil,
            pushedTabIDs: ["home"],
            isPresenting: false
        ))
    }
}
