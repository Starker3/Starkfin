//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// Search history (NER-1060).
struct SearchHistoryTests {

    @Test
    func `new searches go to the top`() {
        let history = SearchHistory().adding("dune").adding("severance")

        #expect(history.entries == ["severance", "dune"])
    }

    @Test
    func `a repeat moves to the top without a duplicate`() {
        let history = SearchHistory().adding("dune").adding("severance").adding("andor").adding("dune")

        #expect(history.entries == ["dune", "andor", "severance"])
    }

    @Test
    func `matching ignores case and surrounding spaces, and the last spelling is kept`() {
        let history = SearchHistory().adding("Dune").adding("severance").adding("  dUNE ")

        #expect(history.entries == ["dUNE", "severance"])
    }

    @Test
    func `blank searches are never saved`() {
        let history = SearchHistory().adding("dune")

        #expect(history.adding("").entries == ["dune"])
        #expect(history.adding("   ").entries == ["dune"])
    }

    @Test
    func `only the last ten are kept`() {
        var history = SearchHistory()
        for number in 1 ... 12 {
            history = history.adding("search \(number)")
        }

        #expect(history.entries.count == SearchHistory.limit)
        #expect(history.entries.first == "search 12")
        #expect(history.entries.last == "search 3")
    }

    @Test
    func `a repeat at the limit does not push anything off`() {
        var history = SearchHistory()
        for number in 1 ... 10 {
            history = history.adding("search \(number)")
        }

        history = history.adding("SEARCH 1")

        #expect(history.entries.count == 10)
        #expect(history.entries.first == "SEARCH 1")
        #expect(history.entries.last == "search 2")
    }

    @Test
    func `one entry is removed, matched ignoring case and spaces`() {
        let history = SearchHistory().adding("dune").adding("severance").adding("andor")

        #expect(history.removing(" Severance ").entries == ["andor", "dune"])
        #expect(history.removing("missing") == history)
    }

    @Test
    func `clearing removes everything`() {
        let history = SearchHistory().adding("dune").adding("andor")

        #expect(history.cleared().isEmpty)
        #expect(history.cleared().entries == [])
    }

    @Test
    func `a stored history that is too long or has repeats is tidied when read`() {
        let history = SearchHistory(entries: ["a", "B", "b", " ", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"])

        #expect(history.entries == ["a", "B", "c", "d", "e", "f", "g", "h", "i", "j"])
    }

    @Test
    func `a messy stored history is tidied as it is decoded`() throws {
        let json = #"{"entries":["a","B","b"," ","c","d","e","f","g","h","i","j","k","l","  A "]}"#
        let history = try JSONDecoder().decode(SearchHistory.self, from: Data(json.utf8))

        // Newest first as stored: a later repeat ("b", "  A ") of an earlier entry is dropped, blanks and the 11th on go.
        #expect(history.entries == ["a", "B", "c", "d", "e", "f", "g", "h", "i", "j"])
        #expect(try JSONDecoder().decode(SearchHistory.self, from: Data("{}".utf8)).isEmpty)
    }

    @Test
    func `accents count as different letters`() {
        let history = SearchHistory().adding("Amélie").adding("Amelie")

        #expect(history.entries == ["Amelie", "Amélie"])
    }

    @Test
    func `it survives being stored`() throws {
        let history = SearchHistory().adding("dune").adding("andor")
        let data = try JSONEncoder().encode(history)

        #expect(try JSONDecoder().decode(SearchHistory.self, from: data) == history)
    }
}
