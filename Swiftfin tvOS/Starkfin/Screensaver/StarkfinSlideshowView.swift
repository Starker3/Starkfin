//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// One picture for the slideshow, already loaded (NER-933).
struct StarkfinSlide {

    let image: UIImage
    /// Called when the picture starts to fade in (caption, clock corner).
    var onShow: @MainActor () -> Void = {}
}

/// The crossfading slideshow shared by Library items, Continue watching and Landscapes (NER-933).
///
/// The image source is abstract: `nextSlide` loads and returns the next picture, or nil when it couldn't
/// (three failures in a row end the show and call `context.fail()`). Two layers at most: the new one fades
/// in over the old, which stays fully opaque, and is removed after the fade.
struct StarkfinSlideshowView: View {

    static let fade: TimeInterval = 2
    private static let maxFailures = 3

    private struct Layer: Identifiable {

        let id = UUID()
        let slide: StarkfinSlide
        /// Fixed for the layer's life: the zoom is anchored near a random corner.
        let anchor = UnitPoint(x: Bool.random() ? 0.125 : 0.875, y: Bool.random() ? 0.125 : 0.875)
    }

    let context: StarkfinScreensaverModeContext
    let nextSlide: @MainActor () async -> StarkfinSlide?

    @State
    private var layers: [Layer] = []

    var body: some View {
        ZStack {
            ForEach(layers) { layer in
                StarkfinSlideLayer(
                    image: layer.slide.image,
                    anchor: layer.anchor,
                    motion: context.motion,
                    duration: context.interval + Self.fade
                )
                // Fade in only; removal is immediate (the old layer is fully covered by then), so its bitmap is freed at once.
                .transition(.asymmetric(insertion: .opacity.animation(.linear(duration: Self.fade)), removal: .identity))
            }
        }
        .ignoresSafeArea()
        .task {
            await run()
        }
    }

    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            guard let slide = await nextSlide() else {
                // Closed while loading: stop, rather than count it as a failed picture.
                guard !Task.isCancelled else { return }

                failures += 1
                if failures >= Self.maxFailures {
                    context.fail()
                    return
                }
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            guard !Task.isCancelled else { return }

            failures = 0
            let layer = Layer(slide: slide)
            layers.append(layer)
            slide.onShow()

            try? await Task.sleep(for: .seconds(Self.fade))
            guard !Task.isCancelled else { return }

            // Drop the old image once the new one is fully in.
            layers.removeAll { $0.id != layer.id }

            try? await Task.sleep(for: .seconds(max(0, context.interval - Self.fade)))
        }
    }
}

/// One picture, filling the screen, with the slow zoom and drift when Motion is on.
private struct StarkfinSlideLayer: View {

    let image: UIImage
    let anchor: UnitPoint
    let motion: Bool
    let duration: TimeInterval

    @State
    private var isMoving = false
    // The anchor makes the picture drift toward the opposite corner by 3% (0.08 x 0.375) with one animated value.

    var body: some View {
        GeometryReader { proxy in
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .scaleEffect(isMoving ? 1.08 : 1, anchor: anchor)
        }
        .onAppear {
            guard motion else { return }

            withAnimation(.linear(duration: duration)) {
                isMoving = true
            }
        }
    }
}
