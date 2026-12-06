//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// The segmented header on a library page (spec 5.3). Raw values are persisted, so don't rename them.
public enum LibraryTabSection: String, CaseIterable, Identifiable, Sendable {

    case forYou
    case browse

    public static let initial: LibraryTabSection = .forYou

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .forYou: "For You"
        case .browse: "Browse"
        }
    }

    /// The `UserDefaults` key that remembers the selection for one library.
    public static func storageKey(libraryID: String) -> String {
        "starkfin.librarySection.\(libraryID)"
    }
}
