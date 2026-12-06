//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// Starkfin's PIN prompt on iOS (iOS foundation spec 2): a dot for each digit typed on iOS's number pad.
/// - A PIN of known length submits on its last digit (`expectedLength`: 4 for a new PIN, the stored length for
///   one being checked).
/// - A checked prompt decides digit by digit (`entryCheck`: the profile lock's unlock prompt and household PINs).
/// - Done submits 4 digits or more; the number pad has no return key (plan ruling R11). Cancel closes it.
/// - Every prompt starts with 4 empty slots (`PinDots`); nothing shown or said comes from a stored PIN's length.
///
/// Shown by `StarkfinPinHost`. The digits are never logged, never shown and never exposed to accessibility.
struct StarkfinPinPad: View {

    let reason: String?
    /// A new PIN being set (`StarkfinPinPrompt.new`): VoiceOver gives its total, 4 digits.
    let isNewPin: Bool
    let expectedLength: Int?
    let entryCheck: StarkfinPinEntryCheck?
    let completion: (Result<String, Error>) -> Void
    /// Called when the sheet appears: the host cancels a request whose sheet never shows.
    var onPresented: () -> Void = {}

    @FocusState
    private var isFieldFocused: Bool

    @State
    private var digits = ""
    @State
    private var isFinished = false

    /// The field takes no more digits than this.
    private var maxLength: Int? {
        min(entryCheck?.maxLength ?? expectedLength ?? Self.hardLimit, Self.hardLimit)
    }

    private static let hardLimit = 30

    /// 4 empty slots to start with, and a dot for each digit past 4 (final fix round B2).
    private var dots: PinDots {
        PinDots(digitCount: digits.count, isNewPin: isNewPin)
    }

    /// On iPad the field sits at the bottom of the sheet, so a keyboard that floats just above the field it types
    /// into clears the title and the dots (final fix round B4). The iPhone's number pad is docked below the sheet.
    private var fieldAtBottom: Bool {
        UIDevice.isPad
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Text(reason ?? L10n.pin)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StarkfinTheme.text)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 18) {
                    ForEach(0 ..< dots.slots, id: \.self) { index in
                        Circle()
                            .fill(index < digits.count ? StarkfinTheme.text : Color.clear)
                            .overlay {
                                Circle()
                                    .strokeBorder(StarkfinTheme.dimText, lineWidth: 2)
                            }
                            .frame(width: 16, height: 16)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: dots.accessibilityLabel))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    isFieldFocused = true
                }

                if !fieldAtBottom {
                    entryField
                }

                Spacer()

                if fieldAtBottom {
                    entryField
                }
            }
            .padding(24)
            .padding(.top, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .starkfinBackground()
            .contentShape(Rectangle())
            .onTapGesture {
                isFieldFocused = true
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.cancel) {
                        finish(.failure(CancellationError()))
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.done) {
                        finish(.success(digits))
                    }
                    .disabled(digits.count < PinLength.default.rawValue)
                }
            }
        }
        // Dark inside the sheet only: `preferredColorScheme` would turn the presenting sheet dark too (final fix
        // round B1).
        .environment(\.colorScheme, .dark)
        .background(StarkfinDarkPresentation())
        .onAppear {
            isFieldFocused = true
            onPresented()
        }
    }

    /// The number pad types here. The field is never seen: the dots stand for its digits. It's a secure field, so
    /// its value isn't exposed to accessibility (VoiceOver, the accessibility tree) while it's focused.
    private var entryField: some View {
        SecureField("", text: Binding(get: { digits }, set: typed))
            .keyboardType(.numberPad)
            .textContentType(nil)
            .autocorrectionDisabled()
            .focused($isFieldFocused)
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .accessibilityHidden(true)
    }

    /// Keeps ASCII digits only, at most `maxLength` of them, then submits once the PIN is whole.
    private func typed(_ text: String) {
        guard !isFinished else { return }

        let entry = String(text.filter { ("0" ... "9").contains($0) })
        guard PinRules.accepts(entry, expectedLength: maxLength) else { return }

        digits = entry

        if let entryCheck {
            switch entryCheck.outcome(entry) {
            case .keepTyping:
                return

            case .clear:
                // The check plays the error haptic itself.
                digits = ""

            case .accept:
                finish(.success(entry))

            case let .fail(error):
                finish(.failure(error))
            }
            return
        }

        if PinRules.isComplete(entry, expectedLength: expectedLength) {
            finish(.success(entry))
        }
    }

    /// Closes the prompt with `result`, once.
    private func finish(_ result: Result<String, Error>) {
        guard !isFinished else { return }

        isFinished = true
        digits = ""
        completion(result)
    }
}

/// Starkfin for iOS: makes the sheet that holds it dark, and only that sheet: its navigation bar and the number pad
/// follow (final fix round B1). The presenting screen keeps its own appearance.
private struct StarkfinDarkPresentation: UIViewControllerRepresentable {

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {

        override func willMove(toParent parent: UIViewController?) {
            super.willMove(toParent: parent)
            presentedRoot(from: parent)?.overrideUserInterfaceStyle = .dark
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            presentedRoot(from: parent)?.overrideUserInterfaceStyle = .dark
        }

        /// The sheet's own controller: the top of this controller's parents, when it was presented. Never the
        /// window's root, which would change the whole app.
        private func presentedRoot(from controller: UIViewController?) -> UIViewController? {
            var current = controller
            while let parent = current?.parent {
                current = parent
            }
            return current?.presentingViewController == nil ? nil : current
        }
    }
}
