//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct TrackOptionsTests {

    private let audioTracks = [
        TrackChoice(index: 1, title: "English - Dolby Digital - 5.1"),
        TrackChoice(index: 2, title: "Japanese - AAC - Stereo"),
    ]

    private let subtitleTracks = [
        TrackChoice(index: 3, title: "English"),
        TrackChoice(index: 4, title: "English - SDH"),
    ]

    @Test
    func `audio marks the selected track`() {
        let options = TrackOptions.audio(audioTracks, selectedIndex: 2)
        #expect(options.map(\.index) == [1, 2])
        #expect(options.map(\.isSelected) == [false, true])
        #expect(options[0].title == "English - Dolby Digital - 5.1")
    }

    @Test
    func `audio without a selection marks nothing`() {
        #expect(TrackOptions.audio(audioTracks, selectedIndex: nil).allSatisfy { !$0.isSelected })
    }

    @Test
    func `subtitles start with off`() {
        let options = TrackOptions.subtitles(subtitleTracks, selectedIndex: 4, isEnabled: true)
        #expect(options.map(\.index) == [TrackOptions.offIndex, 3, 4])
        #expect(options.map(\.title) == ["Off", "English", "English - SDH"])
        #expect(options.map(\.isSelected) == [false, false, true])
    }

    @Test
    func `off is selected when subtitles are off or the track is unknown`() {
        let disabled = TrackOptions.subtitles(subtitleTracks, selectedIndex: 3, isEnabled: false)
        #expect(disabled.map(\.isSelected) == [true, false, false])

        let unknown = TrackOptions.subtitles(subtitleTracks, selectedIndex: 9, isEnabled: true)
        #expect(unknown.map(\.isSelected) == [true, false, false])

        let none = TrackOptions.subtitles([], selectedIndex: -1, isEnabled: false)
        #expect(none == [TrackOption(index: -1, title: "Off", isSelected: true)])
    }

    @Test
    func `drops negative and repeated indexes and names untitled tracks`() {
        let tracks = [
            TrackChoice(index: -1, title: "External placeholder"),
            TrackChoice(index: 5, title: nil),
            TrackChoice(index: 5, title: "Duplicate"),
            TrackChoice(index: 6, title: "  "),
        ]
        let options = TrackOptions.audio(tracks, selectedIndex: 6)
        #expect(options == [
            TrackOption(index: 5, title: "Track 1", isSelected: false),
            TrackOption(index: 6, title: "Track 2", isSelected: true),
        ])
    }
}
