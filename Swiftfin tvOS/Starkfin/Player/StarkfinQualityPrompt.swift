//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// The "slow line" question (NER-793): the profile's setting is Original, nothing is remembered for
/// this title, and the bitrate test came in under the file's bitrate. The resolver waits on the answer;
/// the player shows it as an alert. Closing the player while it's up cancels the resolve.
@MainActor
@Observable
final class StarkfinQualityPrompt {

    static let shared = StarkfinQualityPrompt()

    struct Request: Identifiable {

        let id = UUID()
        let suggested: QualityOption
        let fileBitrate: Int
        let measuredBitrate: Int

        var message: String {
            "This video needs \(QualityLadder.bitrateTitle(fileBitrate)) and the connection measured "
                + "\(QualityLadder.bitrateTitle(measuredBitrate)), so Original may stop to buffer."
        }
    }

    private(set) var request: Request?

    @ObservationIgnored
    private var continuation: CheckedContinuation<QualityOption?, Never>?

    private init() {}

    /// The chosen quality, or `nil` when the resolve was cancelled before an answer. A second question
    /// while one is up answers the first with `nil`.
    func ask(suggested: QualityOption, fileBitrate: Int, measuredBitrate: Int) async -> QualityOption? {
        finish(with: nil)

        let request = Request(suggested: suggested, fileBitrate: fileBitrate, measuredBitrate: measuredBitrate)
        let id = request.id

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.request = request
                self.continuation = continuation
            }
        } onCancel: {
            Task { @MainActor in
                self.cancel(id)
            }
        }
    }

    func answer(_ option: QualityOption) {
        finish(with: option)
    }

    /// A remote's Stop while the question shows (NER-1028 R6): closes it with no answer, as closing the player does.
    func withdraw() {
        finish(with: nil)
    }

    private func cancel(_ id: UUID) {
        guard request?.id == id else { return }

        finish(with: nil)
    }

    private func finish(with option: QualityOption?) {
        let continuation = continuation
        self.continuation = nil
        request = nil
        continuation?.resume(returning: option)
    }
}

extension View {

    /// Asks before a slow line plays Original. Menu plays Original anyway, and says so; nothing is
    /// downgraded quietly.
    func starkfinQualityPrompt() -> some View {
        modifier(StarkfinQualityPromptModifier())
    }
}

private struct StarkfinQualityPromptModifier: ViewModifier {

    /// How long the "Playing Original quality" notice stays up.
    private static let noticeDuration: Duration = .seconds(3)

    private let prompt = StarkfinQualityPrompt.shared

    /// The notice after Original was chosen, so Back on the question doesn't play Original unannounced (NER-819).
    @State
    private var isShowingOriginalNotice = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isShowingOriginalNotice {
                    StarkfinOriginalQualityNotice()
                        .transition(.offset(y: -20).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: isShowingOriginalNotice)
            // One timer, only while the notice is up.
            .task(id: isShowingOriginalNotice) {
                guard isShowingOriginalNotice else { return }

                do {
                    try await Task.sleep(for: Self.noticeDuration)
                } catch {
                    return
                }

                isShowingOriginalNotice = false
            }
            .alert(
                "Slow connection",
                isPresented: Binding(
                    get: { prompt.request != nil },
                    // Only a button answers. SwiftUI can clear this binding before the pressed button's
                    // action runs, so an answer given here could overrule the press (NER-818). The alert
                    // closes once the answer clears the request; cancelling the resolve clears it too.
                    set: { _ in }
                ),
                presenting: prompt.request
            ) { request in
                Button("Play at \(request.suggested.title)") {
                    prompt.answer(request.suggested)
                }

                // Back (Menu) on the alert presses this one, so it plays Original too, which the owner
                // keeps; the notice says so (NER-819).
                Button("Play Original anyway", role: .cancel) {
                    prompt.answer(QualityLadder.original)
                    isShowingOriginalNotice = true
                }
            } message: { request in
                Text(verbatim: request.message)
            }
    }
}

/// "Playing Original quality", in the place and shape of the player's toasts, on a solid fill (no blur).
private struct StarkfinOriginalQualityNotice: View {

    var body: some View {
        Label("Playing Original quality", systemImage: "play.circle")
            .font(.subheadline)
            .fontWeight(.bold)
            .foregroundStyle(StarkfinTheme.text)
            .padding(24)
            .frame(minHeight: 60)
            .background(StarkfinTheme.surface, in: Capsule())
            .padding(.top, 60)
            .allowsHitTesting(false)
    }
}
