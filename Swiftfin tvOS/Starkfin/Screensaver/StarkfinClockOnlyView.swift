//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Clock only (NER-933): black, with a large dim clock at a random spot inside the margins. Each minute it
/// fades out, moves, and fades back in with the new time. Show clock doesn't apply (its row is hidden here).
struct StarkfinClockOnlyView: View {

    private static let fade: TimeInterval = 0.6

    let context: StarkfinScreensaverModeContext

    /// The time on screen; it changes while the clock is faded out.
    @State
    private var shown = Date.now
    /// Where the clock sits in the free space inside the margins, 0...1 on each axis.
    @State
    private var spot = UnitPoint(x: .random(in: 0 ... 1), y: .random(in: 0 ... 1))
    @State
    private var isVisible = true
    @State
    private var clockSize: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.everyMinute) { timeline in
                Text(shown, format: StarkfinScreensaverOverlay.clockFormat)
                    .font(.system(size: 200, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { clockSize = $0 }
                    .position(position(in: proxy.size))
                    .opacity(isVisible ? 1 : 0)
                    .onChange(of: Int((timeline.date.timeIntervalSince1970 / 60).rounded(.down))) {
                        move(to: timeline.date)
                    }
            }
        }
        .ignoresSafeArea()
    }

    private func position(in size: CGSize) -> CGPoint {
        let margin = StarkfinScreensaverOverlay.margin
        let freeWidth = max(0, size.width - 2 * margin - clockSize.width)
        let freeHeight = max(0, size.height - 2 * margin - clockSize.height)
        return CGPoint(
            x: margin + freeWidth * spot.x + clockSize.width / 2,
            y: margin + freeHeight * spot.y + clockSize.height / 2
        )
    }

    private func move(to date: Date) {
        withAnimation(.easeInOut(duration: Self.fade)) {
            isVisible = false
        } completion: {
            shown = date
            spot = UnitPoint(x: .random(in: 0 ... 1), y: .random(in: 0 ... 1))
            withAnimation(.easeInOut(duration: Self.fade)) {
                isVisible = true
            }
        }
    }
}
