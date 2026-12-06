//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// A Jellyfin user view (library) reduced to what the sidebar needs.
public struct LibrarySummary: Equatable, Sendable {

    public let id: String
    public let name: String
    /// Jellyfin `CollectionType` raw value, e.g. `"movies"`. `nil` means a mixed folder library.
    public let collectionType: String?

    public init(id: String, name: String, collectionType: String?) {
        self.id = id
        self.name = name
        self.collectionType = collectionType
    }
}

/// Rules for which libraries get their own sidebar tab, in what order, with which icon.
public enum SidebarLibraries {

    /// Mirrors upstream `CollectionType.supportedCases`.
    public static let supportedCollectionTypes: Set<String> = [
        "boxsets",
        "folders",
        "homevideos",
        "movies",
        "musicvideos",
        "tvshows",
        "livetv",
    ]

    /// Libraries to show, in server order, without unsupported types or ones the user hid from "My Media".
    public static func visible(_ libraries: [LibrarySummary], excludedIDs: Set<String>) -> [LibrarySummary] {
        libraries.filter { library in
            supportedCollectionTypes.contains(library.collectionType ?? "folders") &&
                !excludedIDs.contains(library.id)
        }
    }

    public static func systemImage(for collectionType: String?) -> String {
        switch collectionType {
        case "movies": "film"
        case "tvshows": "tv"
        case "boxsets": "square.stack.fill"
        case "homevideos": "video"
        case "musicvideos": "music.note.tv"
        case "livetv": "play.tv"
        default: "folder"
        }
    }
}
