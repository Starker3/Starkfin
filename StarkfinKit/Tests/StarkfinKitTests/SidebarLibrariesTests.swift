//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SidebarLibrariesTests {

    private let movies = LibrarySummary(id: "m", name: "Movies", collectionType: "movies")
    private let shows = LibrarySummary(id: "t", name: "TV Shows", collectionType: "tvshows")
    private let anime = LibrarySummary(id: "a", name: "Anime", collectionType: "tvshows")
    private let collections = LibrarySummary(id: "c", name: "Collections", collectionType: "boxsets")
    private let playlists = LibrarySummary(id: "p", name: "Playlists", collectionType: "playlists")
    private let music = LibrarySummary(id: "mu", name: "Music", collectionType: "music")
    private let mixed = LibrarySummary(id: "x", name: "Mixed", collectionType: nil)

    @Test
    func `keeps server order`() {
        let result = SidebarLibraries.visible([shows, movies, anime, collections], excludedIDs: [])
        #expect(result == [shows, movies, anime, collections])
    }

    @Test
    func `drops unsupported types`() {
        let result = SidebarLibraries.visible([movies, playlists, music, shows], excludedIDs: [])
        #expect(result == [movies, shows])
    }

    @Test
    func `treats missing type as folders`() {
        let result = SidebarLibraries.visible([mixed], excludedIDs: [])
        #expect(result == [mixed])
    }

    @Test
    func `drops user excluded libraries`() {
        let result = SidebarLibraries.visible([movies, anime, shows], excludedIDs: ["a"])
        #expect(result == [movies, shows])
    }

    @Test
    func `icons per collection type`() {
        #expect(SidebarLibraries.systemImage(for: "movies") == "film")
        #expect(SidebarLibraries.systemImage(for: "tvshows") == "tv")
        #expect(SidebarLibraries.systemImage(for: "boxsets") == "square.stack.fill")
        #expect(SidebarLibraries.systemImage(for: "homevideos") == "video")
        #expect(SidebarLibraries.systemImage(for: "musicvideos") == "music.note.tv")
        #expect(SidebarLibraries.systemImage(for: "livetv") == "play.tv")
        #expect(SidebarLibraries.systemImage(for: "folders") == "folder")
        #expect(SidebarLibraries.systemImage(for: nil) == "folder")
    }
}
