//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The screensaver's corner clock, caption and Landscapes corner shade (NER-933), as on Samsung.
/// Both shift by the burn-in offset each minute.
struct StarkfinScreensaverOverlay: View {

    static let margin: CGFloat = 80
    static let clockFormat = Date.FormatStyle(date: .omitted, time: .shortened, locale: .autoupdatingCurrent)

    private static let captionFade: TimeInterval = 0.8
    /// A new caption fades in this long after it was asked for.
    private static let captionShow: TimeInterval = 1
    private static let shadeFade: TimeInterval = 2
    private static let textShadow = Color.black.opacity(0.55)

    let model: StarkfinScreensaverModel

    @State
    private var caption: StarkfinScreensaverModel.CaptionRequest?
    @State
    private var isCaptionVisible = false
    /// The old caption is fading out; the new one waits for it.
    @State
    private var isSwapping = false

    var body: some View {
        ZStack {
            shades

            TimelineView(.everyMinute) { timeline in
                let offset = ScreensaverRules.burnInOffset(minute: Int((timeline.date.timeIntervalSince1970 / 60).rounded(.down)))

                ZStack {
                    if model.showClock, let corner = model.clockCorner {
                        clock(timeline.date)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
                    }

                    if let caption, let text = caption.caption {
                        captionView(text, corner: caption.corner)
                            .opacity(isCaptionVisible ? 1 : 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: caption.corner.alignment)
                    }
                }
                .padding(Self.margin)
                .offset(x: CGFloat(offset.x), y: CGFloat(offset.y))
            }
        }
        .allowsHitTesting(false)
        .task(id: model.captionRequest) {
            await swapCaption(to: model.captionRequest)
        }
    }

    /// Landscapes: a shade in each top corner; only the clock's corner is on, fading with the photo.
    private var shades: some View {
        ZStack {
            ForEach([ScreensaverCorner.topLeft, .topRight], id: \.self) { corner in
                EllipticalGradient(
                    colors: [.black.opacity(0.45), .clear],
                    center: corner.unitPoint,
                    startRadiusFraction: 0,
                    // CSS `radial-gradient(at <corner>, …, transparent 45%)`: 45% of the way to the far corner.
                    endRadiusFraction: 0.45 * 2.squareRoot()
                )
                .opacity(model.showClock && model.showsCornerShade && model.clockCorner == corner ? 1 : 0)
                .animation(.easeInOut(duration: Self.shadeFade), value: model.clockCorner)
                .animation(.easeInOut(duration: Self.shadeFade), value: model.showsCornerShade)
            }
        }
    }

    private func clock(_ date: Date) -> some View {
        Text(date, format: Self.clockFormat)
            .font(.system(size: 64, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .shadow(color: Self.textShadow, radius: 6, y: 2)
            .fixedSize()
    }

    private func captionView(_ caption: StarkfinScreensaverCaption, corner: ScreensaverCorner) -> some View {
        let trailing = corner == .bottomRight || corner == .topRight

        return VStack(alignment: trailing ? .trailing : .leading, spacing: 4) {
            Text(caption.title)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)

            if let detail = caption.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 22))
                    .foregroundStyle(Color(hex: "#d1d5db"))
                    .opacity(0.7)
            }

            if let progress = caption.progress {
                Capsule()
                    .fill(.white.opacity(0.2))
                    .frame(width: 360, height: 6)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(StarkfinTheme.accent)
                            .frame(width: 360 * min(max(progress, 0), 1), height: 6)
                    }
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(trailing ? .trailing : .leading)
        .shadow(color: Self.textShadow, radius: 6, y: 2)
        .frame(maxWidth: 900, alignment: trailing ? .trailing : .leading)
    }

    /// A shown caption fades out first; the new text and corner go in once it has gone, then fade in.
    private func swapCaption(to request: StarkfinScreensaverModel.CaptionRequest?) async {
        let delay: TimeInterval
        if isCaptionVisible || isSwapping {
            isSwapping = true
            withAnimation(.easeInOut(duration: Self.captionFade)) {
                isCaptionVisible = false
            }
            try? await Task.sleep(for: .seconds(Self.captionFade))
            guard !Task.isCancelled else { return }

            isSwapping = false
            delay = Self.captionShow - Self.captionFade
        } else {
            delay = Self.captionShow
        }

        caption = request
        guard request?.caption != nil else { return }

        try? await Task.sleep(for: .seconds(delay))
        guard !Task.isCancelled else { return }

        withAnimation(.easeInOut(duration: Self.captionFade)) {
            isCaptionVisible = true
        }
    }
}

extension ScreensaverCorner {

    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .topRight: .topTrailing
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        }
    }

    var unitPoint: UnitPoint {
        switch self {
        case .topLeft: .topLeading
        case .topRight: .topTrailing
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        }
    }
}
