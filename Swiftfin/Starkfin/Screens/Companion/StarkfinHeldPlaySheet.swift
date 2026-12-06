//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// A Play held on the TV's Who's Watching for a PIN (NER-1035, spec §1): "Apple TV · Kids is waiting for a PIN", the
/// PIN on the app's household-PIN entry (its own PIN host, as the switch sheet's), and Cancel. A PIN that lives on the
/// TV only: "Type the PIN on the TV." and OK. It closes by itself when the TV plays or gives up.
struct StarkfinHeldPlaySheet: View {

    let prompt: HeldPlayPrompt
    let companion: StarkfinCompanionStore

    var body: some View {
        StarkfinPinHost {
            StarkfinHeldPlayContent(prompt: prompt, companion: companion)
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

private struct StarkfinHeldPlayContent: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @State
    private var model: StarkfinHeldPlayModel
    /// The PIN pad while it's open; closed when the request stops waiting for a PIN.
    @State
    private var pinEntry: Task<Void, Never>?
    /// The pad opens by itself once, when the sheet first shows.
    @State
    private var hasOpenedPad = false
    /// The pad's first opening, waiting for this sheet to finish opening; cancelled if the sheet closes first.
    @State
    private var firstPad: Task<Void, Never>?

    private static let padDelay: Duration = .milliseconds(600)

    init(prompt: HeldPlayPrompt, companion: StarkfinCompanionStore) {
        _model = State(initialValue: StarkfinHeldPlayModel(prompt: prompt, companion: companion))
    }

    private var prompt: HeldPlayPrompt {
        model.prompt
    }

    private var phase: HeldPlayFlow.Phase {
        model.flow.phase
    }

    /// "Type Kids's PIN to play *Bluey* there, or type it on the TV."
    private var message: AttributedString {
        guard prompt.takesPin else { return AttributedString(prompt.messageLead) }

        var title = AttributedString(prompt.titleName)
        title.inlinePresentationIntent = .emphasized

        return AttributedString(prompt.messageLead) + title + AttributedString(prompt.messageTail)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text(prompt.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(StarkfinTheme.text)
                        .accessibilityAddTraits(.isHeader)

                    Text(message)
                        .font(.body)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
                .multilineTextAlignment(.center)

                if phase == .approved {
                    ProgressView()
                        .accessibilityHidden(true)
                }

                if let pinMessage = model.flow.pinMessage {
                    Text(pinMessage)
                        .font(.subheadline)
                        .foregroundStyle(StarkfinTheme.dimText)
                        .multilineTextAlignment(.center)
                }

                buttons
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            // iPad: a readable column.
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .starkfinBackground()
        .onAppear {
            model.start()

            if !hasOpenedPad {
                hasOpenedPad = true

                // Once this sheet has finished opening: a pad asked for while it opens isn't shown.
                firstPad = Task { @MainActor in
                    try? await Task.sleep(for: Self.padDelay)
                    guard !Task.isCancelled else { return }

                    askPin()
                }
            }
        }
        .onChange(of: phase) { _, phase in
            if phase != .waitingForPin {
                pinEntry?.cancel()
                pinEntry = nil
            }
        }
        .onChange(of: model.flow.pinMessage) { _, message in
            if let message {
                AccessibilityNotification.Announcement(message).post()
            }
        }
        .onDisappear {
            firstPad?.cancel()
            pinEntry?.cancel()
            model.stop()
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if prompt.takesPin {
                if phase == .waitingForPin {
                    Button {
                        askPin()
                    } label: {
                        Text(prompt.pinButton)
                    }
                    .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
                    .disabled(model.isSendingPin)
                }

                // Closes only this sheet: the TV's prompt stays, as the person may be at the TV.
                Button {
                    model.close()
                } label: {
                    Text(L10n.cancel)
                }
                .buttonStyle(StarkfinPillButtonStyle())
            } else {
                Button {
                    model.close()
                } label: {
                    Text(L10n.ok)
                }
                .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
            }
        }
    }

    /// The app's household-PIN entry, over this sheet. Cancel leaves the button to open it again.
    private func askPin() {
        guard prompt.takesPin, let authenticationAction, phase == .waitingForPin, pinEntry == nil, !model.isSendingPin else { return }

        pinEntry = Task { @MainActor in
            defer { pinEntry = nil }

            guard let pin = try? await authenticationAction.starkfinServerPin(reason: prompt.message) else { return }

            await model.sendPin(pin)
        }
    }
}
