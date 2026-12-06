//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Logging
import StarkfinKit
import SwiftUI

/// The Landscapes photos for one run, in a shuffled order (no repeat across rounds). Each photo places the
/// clock in its calmer top corner and its caption below, as its list entry says.
@MainActor
private final class StarkfinLandscapeSlides {

    private struct Entry {

        let id: String
        let place: String
        let credit: String
        let clock: ScreensaverCorner?
        let caption: ScreensaverCorner?
        let file: URL
    }

    private static let logger = Logger.swiftfin()

    /// The photo shown last, so the next run doesn't open on it. Kept in memory for the app session.
    private static var lastShown: String?

    private static var bundled: [Entry] {
        StarkfinBundledPhoto.all.compactMap { photo in
            photo.file.map {
                Entry(id: photo.id, place: photo.place, credit: photo.credit, clock: photo.clock, caption: photo.caption, file: $0)
            }
        }
    }

    private let context: StarkfinScreensaverModeContext
    private var entries: [String: Entry] = [:]
    private var shuffle = ScreensaverShuffle(ids: [], random: { 0 })
    private var isBundled = false

    private init(context: StarkfinScreensaverModeContext) {
        self.context = context
    }

    /// The downloaded photos from the verified cached list, or the bundled six when none are on disk.
    static func load(context: StarkfinScreensaverModeContext) async -> StarkfinLandscapeSlides {
        let slides = StarkfinLandscapeSlides(context: context)
        let store = StarkfinPhotoStore.shared

        var downloaded: [Entry] = []
        var needed = 0
        if let list = await store.cachedList() {
            let have = await store.have()
            needed = min(list.photos.count, bundled.count)
            downloaded = ScreensaverPhotos.showable(list: list, have: have).compactMap { photo in
                guard let sha = photo.sizes["2160"]?.sha256, let file = StarkfinPhotoStore.objectURL(sha) else { return nil }

                return Entry(id: photo.id, place: photo.place, credit: photo.credit, clock: photo.clock, caption: photo.caption, file: file)
            }
        }

        // A partial first sync keeps the bundled six until enough photos are on disk.
        if downloaded.isEmpty || downloaded.count < needed {
            logger.info("[screensaver] landscapes: no downloaded photos, showing the bundled six")
            slides.use(bundled, isBundled: true)
        } else {
            slides.use(downloaded, isBundled: false)
        }
        return slides
    }

    private func use(_ list: [Entry], isBundled: Bool) {
        entries = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        shuffle = ScreensaverShuffle(ids: list.map(\.id), avoidFirst: Self.lastShown, random: { Double.random(in: 0 ..< 1) })
        self.isBundled = isBundled
    }

    /// The next photo that loads. If none of the downloaded ones do (the cache was cleared under it), the
    /// bundled six take over, so Landscapes always has something to show.
    /// Returns nil at once when the screensaver has closed (the task is cancelled), so no more photos are decoded.
    func next() async -> StarkfinSlide? {
        for _ in 0 ..< max(1, entries.count) {
            guard !Task.isCancelled else { return stopped() }
            guard let id = shuffle.next(), let entry = entries[id] else { break }

            let image = await StarkfinPhotoStore.decodeImage(at: entry.file)
            guard !Task.isCancelled else { return stopped() }

            if let image {
                return slide(entry, image: image)
            }
            Self.logger.warning("[screensaver] landscapes: could not load \(id), skipped")
        }

        guard !Task.isCancelled else { return stopped() }
        guard !isBundled else { return nil }

        Self.logger.warning("[screensaver] landscapes: no downloaded photo loads, showing the bundled six")
        use(Self.bundled, isBundled: true)
        return await next()
    }

    private func stopped() -> StarkfinSlide? {
        Self.logger.info("[screensaver] landscapes: closed, stopped loading photos")
        return nil
    }

    private func slide(_ entry: Entry, image: UIImage) -> StarkfinSlide {
        let context = context
        return StarkfinSlide(image: image) {
            Self.lastShown = entry.id
            context.showPhoto(
                clock: entry.clock,
                caption: entry.caption,
                text: StarkfinScreensaverCaption(title: entry.place, detail: entry.credit)
            )
        }
    }
}

/// Landscapes (NER-933), the default: the signed photo set downloaded in the background, or the six bundled
/// photos until it is. It never falls back to another mode. The clock, its corner shade and the caption are
/// placed per photo by the overlay; this view adds the bottom scrim under the caption.
struct StarkfinLandscapesView: View {

    let context: StarkfinScreensaverModeContext

    @State
    private var slides: StarkfinLandscapeSlides?

    var body: some View {
        ZStack {
            if let slides {
                StarkfinSlideshowView(context: context) {
                    await slides.next()
                }

                if context.showCaptions {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.6),
                            .init(color: .black.opacity(0.6), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
        }
        .task {
            let loaded = await StarkfinLandscapeSlides.load(context: context)
            guard !Task.isCancelled else { return }

            slides = loaded
        }
    }
}
