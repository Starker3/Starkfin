//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// iOS only: the Apple TV has no status bar or Dynamic Island to fill.

import SwiftUI

extension View {

    /// iPhone: fills the status bar and the Dynamic Island above a hero's picture with the picture mirrored upwards,
    /// blurring more towards the top of the screen (owner 19 Nov). The picture itself still starts below the Dynamic
    /// Island, so none of it is hidden, but the hero reaches the top edge as other apps' do. Apply it to the picture
    /// after its top padding of `inset`, so the strip starts at the top of the screen; nothing is drawn when `inset` is
    /// zero.
    func starkfinHeroTopReflection(sources: [ImageSource], inset: CGFloat) -> some View {
        overlay(alignment: .top) {
            if inset > 0 {
                StarkfinHeroTopReflection(sources: sources, inset: inset)
            }
        }
    }
}

/// The mirrored strip: the picture flipped upwards above its top edge, under layers of growing blur. The blur starts a
/// little inside the picture, so there's no seam where the mirror image meets it.
struct StarkfinHeroTopReflection: View {

    private enum Layout {
        /// How far into the picture the blur starts.
        static let overlap: CGFloat = 28
        /// The lightest blur, under the others. It covers the whole mirror image and fades out inside the picture, so
        /// the page behind never shows through at the picture's top edge.
        static let baseRadius: CGFloat = 5
        /// The stronger blurs stacked on the base, each with where (as a share of the strip, from the top) it's fully
        /// shown and where it has faded out, so the blur grows towards the top. Stepped layers stand in for a variable
        /// blur, which SwiftUI doesn't have.
        static let layers: [(radius: CGFloat, solidTo: CGFloat, clearAt: CGFloat)] = [
            (10, 0.45, 0.78),
            (18, 0.25, 0.55),
            (30, 0.00, 0.32),
        ]
        /// Extra picture drawn above and below the strip and cut off after blurring, so a blur's edge never shows.
        static let blurMargin: CGFloat = 84
        /// A light shade at the very top, so the status bar's white text stays readable on bright art.
        static let topShade: Double = 0.3
    }

    let sources: [ImageSource]
    /// The height above the picture: the status bar and the Dynamic Island.
    let inset: CGFloat

    var body: some View {
        let height = inset + Layout.overlap

        GeometryReader { proxy in
            let width = proxy.size.width

            ZStack(alignment: .top) {
                blurred(width: width, height: height, radius: Layout.baseRadius, solidTo: inset / height, clearAt: 1)

                ForEach(Layout.layers.indices, id: \.self) { index in
                    let layer = Layout.layers[index]

                    blurred(
                        width: width,
                        height: height,
                        radius: layer.radius,
                        solidTo: layer.solidTo,
                        clearAt: layer.clearAt
                    )
                }

                LinearGradient(
                    colors: [.black.opacity(Layout.topShade), .black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: inset)
            }
        }
        .frame(height: height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One blur layer: the strip with its margins, blurred, cut back to the strip, and faded out from `solidTo` to
    /// `clearAt` (shares of the strip, from the top).
    private func blurred(width: CGFloat, height: CGFloat, radius: CGFloat, solidTo: CGFloat, clearAt: CGFloat) -> some View {
        strip(width: width, height: height + 2 * Layout.blurMargin, seam: inset + Layout.blurMargin)
            .blur(radius: radius, opaque: true)
            .padding(.vertical, -Layout.blurMargin)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: solidTo),
                        .init(color: .black.opacity(0), location: clearAt),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
    }

    /// The strip's art, unblurred, `height` tall: the picture from `seam` down, and above it the picture flipped so its
    /// top edge meets itself.
    private func strip(width: CGFloat, height: CGFloat, seam: CGFloat) -> some View {
        let pictureHeight = width * 9 / 16

        return VStack(spacing: 0) {
            art(width: width, height: pictureHeight)
                .scaleEffect(x: 1, y: -1)
            art(width: width, height: pictureHeight)
        }
        .offset(y: seam - pictureHeight)
        .frame(width: width, height: height, alignment: .top)
        .clipped()
    }

    /// The picture as the hero draws it: filling a 16:9 frame at the full width.
    private func art(width: CGFloat, height: CGFloat) -> some View {
        Color.clear
            .frame(width: width, height: height)
            .overlay {
                ImageView(sources)
                    .placeholder { _ in
                        Color.clear
                    }
                    .failure {
                        Color.clear
                    }
                    .id(sources.map(\.url))
                    .aspectRatio(contentMode: .fill)
            }
            .clipped()
    }
}
