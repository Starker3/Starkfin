//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import TVServices

/// Top Shelf for Starkfin. Settings > Top Shelf (in the app) picks what shows; the choice comes through the
/// app group named in this extension's Info.plist (`StarkfinAppGroup`). Raw values match `StarkfinTopShelfStyle`.
///
/// - "animation" (the default, and whenever the app group can't be read): one full-screen item whose preview
///   video is the looping Starkfin banner bundled with this extension.
/// - "still": no content, so the system shows the static Top Shelf image from the app's asset catalog.
final class ContentProvider: TVTopShelfContentProvider {

    override func loadTopShelfContent() async -> TVTopShelfContent? {
        switch Self.chosenStyle() {
        case "still":
            return nil
        default:
            return Self.animatedBanner()
        }
    }

    private static func chosenStyle() -> String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StarkfinAppGroup") as? String,
              !group.isEmpty,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        else { return nil }
        return UserDefaults(suiteName: group)?.string(forKey: "topShelfStyle")
    }

    private static func animatedBanner() -> TVTopShelfContent? {
        let bundle = Bundle(for: ContentProvider.self)
        guard let video = bundle.url(forResource: "starkfin-topshelf", withExtension: "mp4"),
              let still = bundle.url(forResource: "starkfin-topshelf-still", withExtension: "jpg")
        else {
            return nil
        }

        let item = TVTopShelfCarouselItem(identifier: "starkfin-animated-banner")
        item.setImageURL(still, for: .screenScale1x)
        item.setImageURL(still, for: .screenScale2x)
        item.previewVideoURL = video

        return TVTopShelfCarouselContent(style: .actions, items: [item])
    }
}
