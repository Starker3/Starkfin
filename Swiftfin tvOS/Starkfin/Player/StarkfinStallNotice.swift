//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Logging
import SwiftUI

/// While playback waits for data: a centred spinner after 3 s, even with the overlay hidden, and after 10 s
/// the reason when there is one — the server doesn't answer, or the Apple TV is loaded (NER-887,
/// `PlaybackStallAdvice`).
private struct StarkfinStallNoticeModifier: ViewModifier {

    private static let pingInterval: Duration = .seconds(10)

    let mediaSession: MediaSession

    @State
    private var notice: StallNotice = .none

    private var logger: Logger {
        Logger.swiftfin()
    }

    /// The viewer wants it playing and it's waiting for data. Seeking and display switches have their
    /// own feedback; the slow-line question waits on the viewer, not the server.
    private var isStalled: Bool {
        guard mediaSession.playbackRequestStatus != .paused, StarkfinQualityPrompt.shared.request == nil else { return false }

        switch mediaSession.activity {
        case .loading, .buffering:
            return true
        case .seeking, .switchingDisplay, nil:
            return false
        }
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if notice != .none {
                    noticeView
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: notice)
            .task(id: isStalled) {
                guard isStalled else {
                    notice = .none
                    return
                }

                await watchStall()
            }
    }

    private var noticeView: some View {
        // One dark panel, so the spinner shows over a bright paused frame too.
        VStack(spacing: 20) {
            ProgressView()
                .tint(.white)

            if let message = notice.message {
                Text(message)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, notice.message == nil ? 28 : 40)
        .padding(.vertical, 28)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func watchStall() async {
        let clock = ContinuousClock()
        let start = clock.now
        var reachable: Bool?
        var lastPing: ContinuousClock.Instant?

        while !Task.isCancelled {
            if clock.now - start >= PlaybackStallAdvice.reasonDelay,
               lastPing.map({ clock.now - $0 >= Self.pingInterval }) ?? true
            {
                lastPing = clock.now
                reachable = await StarkfinServerPing.isReachable()
                guard !Task.isCancelled else { return }
            }

            let loads = StarkfinDeviceLoadMonitor.shared.recent
            let next = PlaybackStallAdvice.notice(stalledFor: clock.now - start, serverReachable: reachable, loads: loads)

            if next != notice {
                notice = next

                if next.message != nil {
                    let load = loads.last.map { StarkfinDeviceLoadMonitor.describe($0) } ?? "no load sample"
                    logger.warning(
                        "Playback stalled \(Int((clock.now - start).components.seconds)) s: \(next), server answers: \(reachable.map(String.init) ?? "unknown"), \(load)"
                    )
                }
            }

            try? await Task.sleep(for: .seconds(1))
        }
    }
}

extension View {

    /// Shows that playback is waiting, and why when it can tell (NER-887).
    func starkfinStallNotice(_ mediaSession: MediaSession) -> some View {
        modifier(StarkfinStallNoticeModifier(mediaSession: mediaSession))
    }
}
