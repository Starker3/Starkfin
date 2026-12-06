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

/// Search's kept suggestions (NER-1070).
struct SearchSuggestionsTests {

    @Test
    func `titles keep the server's order`() {
        let suggestions = SearchSuggestions(titles: ["Dune", "Andor", "Bluey"])

        #expect(suggestions.titles == ["Dune", "Andor", "Bluey"])
    }

    @Test
    func `titles are trimmed, and blanks and repeats are dropped`() {
        let suggestions = SearchSuggestions(titles: [" Dune ", "", "   ", "andor", "DUNE", "Andor "])

        #expect(suggestions.titles == ["Dune", "andor"])
    }

    @Test
    func `only the first ten are kept`() {
        let suggestions = SearchSuggestions(titles: (1 ... 12).map { "Title \($0)" })

        #expect(suggestions.titles.count == SearchSuggestions.limit)
        #expect(suggestions.titles.first == "Title 1")
        #expect(suggestions.titles.last == "Title 10")
    }

    @Test
    func `repeats don't use up the limit`() {
        let titles = ["a", "A", "a "] + (1 ... 10).map { "Title \($0)" }
        let suggestions = SearchSuggestions(titles: titles)

        #expect(suggestions.titles.count == 10)
        #expect(suggestions.titles.first == "a")
        #expect(suggestions.titles.last == "Title 9")
    }

    @Test
    func `accents count as different letters`() {
        #expect(SearchSuggestions(titles: ["Amélie", "Amelie"]).titles == ["Amélie", "Amelie"])
    }

    @Test
    func `a messy stored list is tidied as it is decoded`() throws {
        let json = #"{"titles":["Dune"," ","dune","Andor ","1","2","3","4","5","6","7","8","9"]}"#
        let suggestions = try JSONDecoder().decode(SearchSuggestions.self, from: Data(json.utf8))

        #expect(suggestions.titles == ["Dune", "Andor", "1", "2", "3", "4", "5", "6", "7", "8"])
    }

    @Test
    func `nothing stored reads as empty`() throws {
        #expect(try JSONDecoder().decode(SearchSuggestions.self, from: Data("{}".utf8)).isEmpty)
        #expect(SearchSuggestions().isEmpty)
    }

    @Test
    func `it survives being stored`() throws {
        let suggestions = SearchSuggestions(titles: ["Dune", "Andor"])
        let data = try JSONEncoder().encode(suggestions)

        #expect(try JSONDecoder().decode(SearchSuggestions.self, from: data) == suggestions)
    }

    @Test
    func `the limits they were fetched under survive being stored`() throws {
        let suggestions = SearchSuggestions(titles: ["Bluey"], limits: .kids)
        let data = try JSONEncoder().encode(suggestions)

        #expect(try JSONDecoder().decode(SearchSuggestions.self, from: data).limits == .kids)
    }

    @Test
    func `titles kept before limits were recorded read with unknown limits`() throws {
        let json = #"{"titles":["Dune"]}"#

        #expect(try JSONDecoder().decode(SearchSuggestions.self, from: Data(json.utf8)).limits == nil)
    }
}

extension ProfileContentLimits {

    static let unlimited = ProfileContentLimits(
        maxParentalRating: nil, maxParentalSubRating: nil, blockUnratedItems: [], blockedTags: [], allowedTags: [],
        enableAllFolders: true, enabledFolders: [], blockedMediaFolders: [], enableAllChannels: true,
        enabledChannels: [], blockedChannels: []
    )

    static let kids = limits(rating: 7)

    static func limits(
        rating: Int? = 7,
        unrated: [String] = ["Movie"],
        blockedTags: [String] = ["horror"],
        allowedTags: [String] = [],
        allFolders: Bool = false,
        folders: [String] = ["a1", "b2"],
        channels: [String] = []
    ) -> ProfileContentLimits {
        ProfileContentLimits(
            maxParentalRating: rating, maxParentalSubRating: nil, blockUnratedItems: unrated, blockedTags: blockedTags,
            allowedTags: allowedTags, enableAllFolders: allFolders, enabledFolders: folders, blockedMediaFolders: nil,
            enableAllChannels: false, enabledChannels: channels, blockedChannels: nil
        )
    }
}

/// A profile's content limits (NER-1070).
struct ProfileContentLimitsTests {

    @Test
    func `order, repeats and tag casing don't count as a change`() {
        let a = ProfileContentLimits.limits(blockedTags: ["Horror", "gore"], folders: ["b2", "a1", "a1"])
        let b = ProfileContentLimits.limits(blockedTags: ["gore", "horror"], folders: ["a1", "b2"])

        #expect(a == b)
    }

    @Test
    func `each narrowing part of the policy counts`() {
        let base = ProfileContentLimits.kids

        #expect(base != .limits(rating: 13))
        #expect(base != .limits(rating: nil))
        #expect(base != .limits(unrated: []))
        #expect(base != .limits(blockedTags: []))
        #expect(base != .limits(allowedTags: ["kids"]))
        #expect(base != .limits(allFolders: true))
        #expect(base != .limits(folders: ["a1"]))
        #expect(base != .limits(channels: ["c3"]))
        #expect(base != .unlimited)
    }

    @Test
    func `missing lists and flags read as empty and false`() {
        let missing = ProfileContentLimits(
            maxParentalRating: nil, maxParentalSubRating: nil, blockUnratedItems: nil, blockedTags: nil,
            allowedTags: nil, enableAllFolders: nil, enabledFolders: nil, blockedMediaFolders: nil,
            enableAllChannels: nil, enabledChannels: nil, blockedChannels: nil
        )

        #expect(missing.blockedTags == [])
        #expect(!missing.enableAllFolders)
    }
}

/// Suggestions only ever show, or are kept, for the profile they were fetched for and under its current limits
/// (NER-1070).
struct SearchSuggestionsScreenTests {

    /// Stands in for the signed-in profile; the screen reads it every time.
    private final class Session {
        var userID: String? = "parent"
    }

    private let session = Session()

    private func screen() -> SearchSuggestionsScreen {
        SearchSuggestionsScreen { [session] in session.userID }
    }

    private let parentTitles = SearchSuggestions(titles: ["Grown Up Movie"], limits: .unlimited)

    @Test
    func `opening shows kept titles fetched under the same limits, and asks for a fetch once`() {
        var screen = screen()

        let fetches = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)
        #expect(fetches)
        #expect(screen.titles == ["Grown Up Movie"])

        let fetchesAgain = screen.open(for: "parent", kept: SearchSuggestions(), limits: .unlimited)
        #expect(!fetchesAgain)
        #expect(screen.titles == ["Grown Up Movie"])
    }

    @Test
    func `kept titles fetched under other limits don't show, and the fetch shows at once`() {
        session.userID = "kids"
        var screen = screen()
        let keptUnderNoLimit = SearchSuggestions(titles: ["Grown Up Movie"], limits: .unlimited)

        let fetches = screen.open(for: "kids", kept: keptUnderNoLimit, limits: .kids)
        #expect(fetches)
        #expect(screen.titles == [])

        let stored = screen.fetched(["Bluey"], for: "kids")
        #expect(stored == SearchSuggestions(titles: ["Bluey"], limits: .kids))
        #expect(screen.titles == ["Bluey"])
    }

    @Test
    func `kept titles don't show when either set of limits is unknown`() {
        var screen = screen()
        let fetches = screen.open(for: "parent", kept: parentTitles, limits: nil)
        #expect(fetches)
        #expect(screen.titles == [])

        session.userID = "other"
        var other = self.screen()
        let otherFetches = other.open(for: "other", kept: SearchSuggestions(titles: ["Old"]), limits: .unlimited)
        #expect(otherFetches)
        #expect(other.titles == [])
    }

    @Test
    func `a second fetch is stored as fetched while the titles on screen stay`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: SearchSuggestions(), limits: .unlimited)

        let first = screen.fetched(["Grown Up Movie"], for: "parent")
        #expect(first?.titles == ["Grown Up Movie"])
        #expect(screen.titles == ["Grown Up Movie"])

        let second = screen.fetched(["Other"], for: "parent")
        #expect(second == SearchSuggestions(titles: ["Other"], limits: .unlimited))
        #expect(screen.titles == ["Grown Up Movie"])
    }

    @Test
    func `a fresh policy read with other limits hides kept titles at once, before the fetch arrives`() {
        // The device's copy of the policy was stale: kept titles matched it, the fresh policy is stricter.
        var screen = screen()
        _ = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)
        #expect(screen.titles == ["Grown Up Movie"])

        let restore = screen.limitsRead(.kids, for: "parent")
        #expect(restore == nil)
        #expect(screen.titles == [])

        // The fetch, whenever it comes (or never), is labelled with the fresh limits and shows.
        let stored = screen.fetched(["Bluey"], for: "parent")
        #expect(stored == SearchSuggestions(titles: ["Bluey"], limits: .kids))
        #expect(screen.titles == ["Bluey"])
    }

    @Test
    func `a fresh policy read after the fetch relabels the fetch and shows it in place of kept titles`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)

        let first = screen.fetched(["Bluey"], for: "parent")
        #expect(first == SearchSuggestions(titles: ["Bluey"], limits: .unlimited))
        #expect(screen.titles == ["Grown Up Movie"])

        let restore = screen.limitsRead(.kids, for: "parent")
        #expect(restore == SearchSuggestions(titles: ["Bluey"], limits: .kids))
        #expect(screen.titles == ["Bluey"])
    }

    @Test
    func `a fresh policy read that matches, or has no policy, changes nothing`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)

        let same = screen.limitsRead(.unlimited, for: "parent")
        let missing = screen.limitsRead(nil, for: "parent")
        #expect(same == nil)
        #expect(missing == nil)
        #expect(screen.titles == ["Grown Up Movie"])

        let stored = screen.fetched(["Other"], for: "parent")
        #expect(stored == SearchSuggestions(titles: ["Other"], limits: .unlimited))
        #expect(screen.titles == ["Grown Up Movie"])
    }

    @Test
    func `a parent's policy read that finishes after switching to Kids changes nothing`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)
        _ = screen.fetched(["Other"], for: "parent")

        session.userID = "kids"
        let restore = screen.limitsRead(.kids, for: "parent")
        #expect(restore == nil)
        #expect(screen.titles == [])
    }

    @Test
    func `opening again for another profile forgets the last profile's fresh limits and fetch`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: SearchSuggestions(), limits: .unlimited)
        _ = screen.limitsRead(.kids, for: "parent")
        _ = screen.fetched(["Grown Up Movie"], for: "parent")

        session.userID = "kids"
        _ = screen.open(for: "kids", kept: SearchSuggestions(), limits: .kids)
        let stored = screen.fetched(["Bluey"], for: "kids")
        #expect(stored == SearchSuggestions(titles: ["Bluey"], limits: .kids))
        #expect(screen.titles == ["Bluey"])
    }

    @Test
    func `a parent's fetch that finishes after switching to Kids is neither stored nor shown`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: SearchSuggestions(), limits: .unlimited)

        // The parent's fetch is in flight when the Kids profile becomes current.
        session.userID = "kids"
        let stored = screen.fetched(["Grown Up Movie"], for: "parent")
        #expect(stored == nil)
        #expect(screen.titles == [])

        // The Kids profile's own screen and fetch.
        var kids = self.screen()
        _ = kids.open(for: "kids", kept: SearchSuggestions(), limits: .kids)
        let late = kids.fetched(["Grown Up Movie"], for: "parent")
        #expect(late == nil)
        let own = kids.fetched(["Bluey"], for: "kids")
        #expect(own?.titles == ["Bluey"])
        #expect(kids.titles == ["Bluey"])
    }

    @Test
    func `a fetch for a profile the screen hasn't opened for yet is dropped`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)

        session.userID = "kids"
        let parents = screen.fetched(["Grown Up Movie"], for: "parent")
        let kids = screen.fetched(["Bluey"], for: "kids")
        #expect(parents == nil)
        #expect(kids == nil)
        #expect(screen.titles == [])
    }

    @Test
    func `shown titles hide as soon as the current profile is another`() {
        var screen = screen()
        _ = screen.open(for: "parent", kept: parentTitles, limits: .unlimited)

        session.userID = "kids"
        #expect(screen.titles == [])
        session.userID = nil
        #expect(screen.titles == [])
    }
}
