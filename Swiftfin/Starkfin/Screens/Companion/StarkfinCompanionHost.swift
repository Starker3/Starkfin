//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Puts the TV companion on the tabs (iOS part 4 spec): the store in the environment (Play and the TV button read
/// it), the companion's sheets, the session reads at `pollSeconds`' pace, and the notes as toasts. Applied once, to
/// `StarkfinTabView`'s `TabView`.
private struct StarkfinCompanionHost: ViewModifier {

    @Environment(\.scenePhase)
    private var scenePhase

    /// How long a note stays up: "Living Room is no longer available." comes unasked, so it stays longer than the usual 2 s.
    private static let noteSeconds: TimeInterval = 4

    @Toaster
    private var toaster

    @Bindable
    var companion: StarkfinCompanionStore

    func body(content: Content) -> some View {
        content
            .sheet(item: $companion.sheet) { sheet in
                switch sheet {
                case .list:
                    StarkfinTVListSheet(companion: companion)

                case let .playOn(intent):
                    StarkfinTVListSheet(companion: companion) { session in
                        companion.play(intent, on: session)
                    }

                case .remote:
                    StarkfinRemoteSheet(companion: companion)

                case let .switchProfile(offer):
                    StarkfinSwitchProfileSheet(offer: offer, companion: companion)

                case let .heldPlay(prompt):
                    StarkfinHeldPlaySheet(prompt: prompt, companion: companion)
                }
            }
            .environment(\.starkfinCompanion, companion)
            // The reads: restarted when the pace changes; stopped in the background and when the tabs go (a profile
            // switch), as SwiftUI cancels the task.
            .task(id: companion.pollSeconds(isAppActive: scenePhase == .active)) {
                guard let seconds = companion.pollSeconds(isAppActive: scenePhase == .active) else { return }

                while !Task.isCancelled {
                    await companion.refresh()
                    try? await Task.sleep(for: .seconds(seconds))
                }
            }
            .onChange(of: companion.notice) { _, notice in
                guard notice != nil, let note = companion.takeNotice() else { return }

                toaster.present(note, systemName: "tv", duration: Self.noteSeconds)
            }
    }
}

extension View {

    /// The TV companion on the tabs (`StarkfinCompanionHost`).
    func starkfinCompanionHost(_ companion: StarkfinCompanionStore) -> some View {
        modifier(StarkfinCompanionHost(companion: companion))
    }
}
