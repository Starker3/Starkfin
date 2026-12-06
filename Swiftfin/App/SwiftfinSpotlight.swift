//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CoreSpotlight
import Foundation

struct SwiftfinSpotlight {
    private let mainIndex = CSSearchableIndex(name: "SwiftfinAppIndex")

    func addSwiftfinToSpotlight() {
        Task.detached {
            // Starkfin: the entry is Starkfin's, under its own name and bundle ID, not "Jellyfin" and
            // org.jellyfin.swiftfin (App Store readiness C6). Earlier builds indexed that one, so it is removed first.
            try? await mainIndex.deleteSearchableItems(withIdentifiers: ["org.jellyfin.swiftfin"])

            let attributeSet = CSSearchableItemAttributeSet(contentType: UTType.application)
            attributeSet.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Starkfin"

            let searchableItem = CSSearchableItem(
                uniqueIdentifier: Bundle.main.bundleIdentifier ?? "starkfin",
                domainIdentifier: nil,
                attributeSet: attributeSet
            )

            try? await mainIndex.indexSearchableItems([searchableItem])
        }
    }
}
