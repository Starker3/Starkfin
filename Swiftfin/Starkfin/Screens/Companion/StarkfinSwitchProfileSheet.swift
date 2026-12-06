//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// A refused Play's sheet (NER-1026, spec §1): "Non Sequitur can't play on Apple TV · Kids", then Switch Apple TV to
/// main, Switch this phone to Kids, or Cancel. Its own PIN host shows the household PIN pad over it, as every
/// sheet that asks for a PIN does.
struct StarkfinSwitchProfileSheet: View {

    let offer: CompanionSwitchOffer
    let companion: StarkfinCompanionStore

    var body: some View {
        StarkfinPinHost {
            StarkfinSwitchProfileContent(offer: offer, companion: companion)
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

private struct StarkfinSwitchProfileContent: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @State
    private var model: StarkfinSwitchProfileModel
    /// The PIN pad while it's open, closed when the TV stops waiting (a PIN typed on the TV).
    @State
    private var pinEntry: Task<Void, Never>?

    init(offer: CompanionSwitchOffer, companion: StarkfinCompanionStore) {
        _model = State(initialValue: StarkfinSwitchProfileModel(offer: offer, companion: companion))
    }

    private var phase: CompanionSwitchFlow.Phase? {
        model.flow?.phase
    }

    /// The phone's PIN may not have reached the TV: it can still be typed there (`CompanionSwitchFlow.hintsPinOnTV`).
    private var showsPinOnTVHint: Bool {
        phase == .switching && model.flow?.hintsPinOnTV == true
    }

    /// The status line as VoiceOver hears it: with the hint when it shows, in one announcement, since the hint appears
    /// as the status turns to "Switching…" and a second announcement would cut the first off.
    private var spokenStatus: String? {
        guard let text = model.statusText else { return nil }

        return showsPinOnTVHint ? text + " " + model.offer.pinOnTVHint : text
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if phase == nil {
                    choices
                } else {
                    switching
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            // iPad: a readable column.
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .starkfinBackground()
        .onChange(of: model.pinPadOpenings) { _, _ in
            askPin()
        }
        .onChange(of: phase) { _, phase in
            if phase != .waitingForPin {
                pinEntry?.cancel()
                pinEntry = nil
            }
        }
        .onChange(of: spokenStatus) { _, text in
            if let text {
                AccessibilityNotification.Announcement(text).post()
            }
        }
        .onChange(of: model.flow?.pinMessage) { _, message in
            if let message {
                AccessibilityNotification.Announcement(message).post()
            }
        }
        .onDisappear {
            pinEntry?.cancel()
            model.stop()
        }
    }

    // MARK: - The three choices

    private var choices: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text(model.offer.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.text)
                    .accessibilityAddTraits(.isHeader)

                Text(model.offer.message)
                    .font(.body)
                    .foregroundStyle(StarkfinTheme.dimText)
            }
            .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                Button {
                    model.switchTV()
                } label: {
                    Text(model.offer.switchTVButton)
                }
                .buttonStyle(StarkfinPillButtonStyle(isProminent: true))

                if let switchPhone = model.offer.switchPhoneButton {
                    Button {
                        model.switchPhone(authenticationAction: authenticationAction)
                    } label: {
                        Text(switchPhone)
                    }
                    .buttonStyle(StarkfinPillButtonStyle())
                }

                Button {
                    model.close()
                } label: {
                    Text(L10n.cancel)
                }
                .buttonStyle(StarkfinPillButtonStyle())
            }
        }
    }

    // MARK: - Switching the TV

    private var switching: some View {
        VStack(spacing: 20) {
            if phase == .sending || phase == .switching || phase == .switched {
                ProgressView()
                    .accessibilityHidden(true)
            }

            if let text = model.statusText {
                Text(text)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.text)
                    .multilineTextAlignment(.center)
            }

            if showsPinOnTVHint {
                Text(model.offer.pinOnTVHint)
                    .font(.subheadline)
                    .foregroundStyle(StarkfinTheme.dimText)
                    .multilineTextAlignment(.center)
            }

            if phase == .waitingForPin {
                if let message = model.flow?.pinMessage {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(StarkfinTheme.dimText)
                        .multilineTextAlignment(.center)
                }

                Button {
                    askPin()
                } label: {
                    Text(CompanionCopy.enterHouseholdPin)
                }
                .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
                .disabled(model.isSendingPin)
            }

            Button {
                model.close()
            } label: {
                Text(phase == .failed ? L10n.ok : L10n.cancel)
            }
            .buttonStyle(StarkfinPillButtonStyle())
        }
    }

    /// The app's household-PIN entry, over this sheet (plan ruling I5). Cancel leaves the button to open it again.
    private func askPin() {
        guard let authenticationAction, phase == .waitingForPin, pinEntry == nil, !model.isSendingPin else { return }

        pinEntry = Task { @MainActor in
            defer { pinEntry = nil }

            guard let pin = try? await authenticationAction.starkfinServerPin(reason: model.offer.pinNeeded) else { return }

            await model.sendPin(pin)
        }
    }
}
