//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One audio or subtitle stream, as plain values.
public struct TrackChoice: Equatable, Sendable {

    /// Jellyfin's stream index.
    public var index: Int
    public var title: String?

    public init(index: Int, title: String?) {
        self.index = index
        self.title = title
    }
}

/// One chip in the panel's Audio & Subtitles tab.
public struct TrackOption: Equatable, Identifiable, Sendable {

    public var index: Int
    public var title: String
    public var isSelected: Bool

    public var id: Int {
        index
    }

    public init(index: Int, title: String, isSelected: Bool) {
        self.index = index
        self.title = title
        self.isSelected = isSelected
    }
}

public enum TrackOptions {

    /// The index of the subtitle "Off" chip, matching upstream's "no track" index.
    public static let offIndex = -1

    /// One chip per audio track; the selected one is marked.
    public static func audio(_ tracks: [TrackChoice], selectedIndex: Int?) -> [TrackOption] {
        options(for: tracks) { $0 == selectedIndex }
    }

    /// "Off", then one chip per subtitle track. "Off" is selected when subtitles are off or no
    /// listed track matches.
    public static func subtitles(_ tracks: [TrackChoice], selectedIndex: Int, isEnabled: Bool) -> [TrackOption] {
        let isTrackSelected = isEnabled && tracks.contains { $0.index == selectedIndex && $0.index >= 0 }
        let trackOptions = options(for: tracks) { isTrackSelected && $0 == selectedIndex }

        return [TrackOption(index: offIndex, title: "Off", isSelected: !isTrackSelected)] + trackOptions
    }

    /// Drops negative indexes and duplicates; untitled tracks become "Track N".
    private static func options(for tracks: [TrackChoice], isSelected: (Int) -> Bool) -> [TrackOption] {
        var seen: Set<Int> = []

        return tracks
            .filter { $0.index >= 0 && seen.insert($0.index).inserted }
            .enumerated()
            .map { position, track in
                let title = track.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                return TrackOption(
                    index: track.index,
                    title: title.isEmpty ? "Track \(position + 1)" : title,
                    isSelected: isSelected(track.index)
                )
            }
    }
}
