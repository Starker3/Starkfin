//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import JellyfinAPI
import Nuke
import StarkfinKit
import SwiftUI

/// Loads the picture for one item: its own backdrop (the series' first for episodes), then the other.
@MainActor
private func loadBackdrop(for item: BaseItemDto) async -> UIImage? {
    let options = ImageSourceOptions(maxWidth: 3840 / max(1, UITraitCollection.current.displayScale))
    let own = item.imageSource(.backdrop, itemID: item.id, environment: options)
    let parent = item.imageSource(
        .backdrop,
        itemID: item.parentBackdropItemID,
        tag: item.parentBackdropImageTags?.first,
        environment: options
    )
    let ordered = item.type == .episode ? [parent, own] : [own, parent]

    for url in ordered.compactMap(\.?.url) {
        // Decoded 4K bitmaps (~33 MB) stay out of Nuke's memory cache so the old one is freed after the fade.
        let request = ImageRequest(url: url, options: [.disableMemoryCacheReads, .disableMemoryCacheWrites])
        if let image = try? await ImagePipeline.shared.image(for: request) {
            return image
        }
    }
    return nil
}

private extension BaseItemDto {

    /// Has a backdrop of its own, or (episodes) its series'.
    var hasBackdrop: Bool {
        !(backdropImageTags ?? []).isEmpty || !(parentBackdropImageTags ?? []).isEmpty
    }
}

/// Items with a title and picture, kept in a shuffled order (no repeat across rounds).
@MainActor
private final class StarkfinItemSlides {

    private var items: [String: BaseItemDto]
    private var shuffle: ScreensaverShuffle
    private let caption: (BaseItemDto) -> StarkfinScreensaverCaption
    private let context: StarkfinScreensaverModeContext

    init(items: [BaseItemDto], context: StarkfinScreensaverModeContext, caption: @escaping (BaseItemDto) -> StarkfinScreensaverCaption) {
        var byID: [String: BaseItemDto] = [:]
        for item in items {
            if let id = item.id {
                byID[id] = item
            }
        }
        self.items = byID
        self.shuffle = ScreensaverShuffle(ids: Array(byID.keys), random: { Double.random(in: 0 ..< 1) })
        self.caption = caption
        self.context = context
    }

    func next() async -> StarkfinSlide? {
        guard let id = shuffle.next(), let item = items[id], let image = await loadBackdrop(for: item) else { return nil }

        let caption = caption(item)
        let context = context
        return StarkfinSlide(image: image) {
            context.setCaption(caption)
        }
    }
}

/// The scrims under the caption (bottom) and clock (top right) that both modes draw.
private struct StarkfinItemScrims: View {

    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.6),
                    .init(color: .black.opacity(0.75), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            EllipticalGradient(
                colors: [.black.opacity(0.45), .clear],
                center: .topTrailing,
                startRadiusFraction: 0,
                endRadiusFraction: 0.45 * 2.squareRoot()
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Shared frame of the two item modes: load, then slideshow with scrims; report failure when empty.
private struct StarkfinItemModeView: View {

    let context: StarkfinScreensaverModeContext
    let load: () async throws -> [BaseItemDto]
    let caption: (BaseItemDto) -> StarkfinScreensaverCaption

    @State
    private var slides: StarkfinItemSlides?

    var body: some View {
        ZStack {
            if let slides {
                StarkfinSlideshowView(context: context) {
                    await slides.next()
                }

                StarkfinItemScrims()
            }
        }
        .task {
            guard let items = await (try? load())?.filter(\.hasBackdrop), !items.isEmpty, !Task.isCancelled else {
                if !Task.isCancelled {
                    context.fail()
                }
                return
            }

            slides = StarkfinItemSlides(items: items, context: context, caption: caption)
        }
    }
}

/// Library items (NER-933): random movies and series backdrops, with title and year.
struct StarkfinLibraryItemsView: View {

    let context: StarkfinScreensaverModeContext

    var body: some View {
        StarkfinItemModeView(context: context, load: Self.load) { item in
            StarkfinScreensaverCaption(
                title: item.displayTitle,
                detail: item.productionYear.map { String($0) }
            )
        }
    }

    private static func load() async throws -> [BaseItemDto] {
        guard let session = Container.shared.currentUserSession() else { return [] }

        var parameters = Paths.GetItemsParameters()
        parameters.enableImageTypes = [.backdrop]
        parameters.includeItemTypes = [.movie, .series]
        parameters.isRecursive = true
        parameters.limit = 60
        parameters.sortBy = [.random]
        parameters.userID = session.user.id

        let response = try await session.client.send(Paths.getItems(parameters: parameters))
        return response.value.items ?? []
    }
}

/// Continue watching (NER-933): resumable items and Next up, with "S1 E2 · 12 min left" and a progress bar.
struct StarkfinContinueWatchingView: View {

    let context: StarkfinScreensaverModeContext

    var body: some View {
        StarkfinItemModeView(context: context, load: Self.load) { item in
            let caption = ScreensaverRules.continueCaption(
                seriesName: item.seriesName,
                name: item.name,
                season: item.parentIndexNumber,
                episode: item.indexNumber,
                runTimeTicks: item.runTimeTicks,
                positionTicks: item.userData?.playbackPositionTicks
            )
            return StarkfinScreensaverCaption(title: caption.title, detail: caption.detail, progress: caption.progress)
        }
    }

    private static func load() async throws -> [BaseItemDto] {
        guard let session = Container.shared.currentUserSession() else { return [] }

        var resume = Paths.GetResumeItemsParameters()
        resume.enableUserData = true
        resume.limit = 24
        resume.mediaTypes = [.video]
        resume.userID = session.user.id

        var nextUp = Paths.GetNextUpParameters()
        nextUp.enableUserData = true
        nextUp.limit = 24
        nextUp.userID = session.user.id

        async let resumed = session.client.send(Paths.getResumeItems(parameters: resume))
        async let upNext = session.client.send(Paths.getNextUp(parameters: nextUp))

        let all = await ((try? resumed.value.items) ?? []) + ((try? upNext.value.items) ?? [])
        var seen = Set<String>()
        return all.filter { item in
            guard let id = item.id else { return false }

            return seen.insert(id).inserted
        }
    }
}
