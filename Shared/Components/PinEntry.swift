//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension View {

    func pinEntry(
        isPresented: Binding<Bool>,
        requestID: UUID? = nil,
        reason: String? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) -> some View {
        modifier(
            PinEntryModifier(
                isPresented: isPresented,
                requestID: requestID,
                reason: reason,
                completion: completion
            )
        )
    }
}

#if os(tvOS)
extension View {

    /// Starkfin: `expectedLength` submits the PIN as soon as it has that many digits, without Done.
    /// `entryCheck` decides at each length instead: the profile lock's unlock prompt (NER-935).
    func pinEntry(
        isPresented: Binding<Bool>,
        requestID: UUID? = nil,
        reason: String? = nil,
        expectedLength: Int?,
        entryCheck: StarkfinPinEntryCheck? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) -> some View {
        modifier(
            PinEntryModifier(
                isPresented: isPresented,
                requestID: requestID,
                reason: reason,
                completion: completion,
                expectedLength: expectedLength,
                entryCheck: entryCheck
            )
        )
    }
}
#endif

private struct PinEntryModifier: ViewModifier {

    @Binding
    var isPresented: Bool

    let requestID: UUID?
    let reason: String?
    let completion: (Result<String, Error>) -> Void
    #if os(tvOS)
    // Starkfin: see `pinEntry(isPresented:requestID:reason:expectedLength:entryCheck:completion:)`.
    var expectedLength: Int?
    var entryCheck: StarkfinPinEntryCheck?
    #endif

    @State
    private var pin = ""

    private func finish(_ result: Result<String, Error>) {
        pin = ""
        isPresented = false
        completion(result)
    }

    func body(content: Content) -> some View {
        content
            #if os(tvOS)
                .background {
                    if isPresented {
                        PinTextField(
                            isPresented: isPresented,
                            reason: reason,
                            expectedLength: expectedLength,
                            entryCheck: entryCheck,
                            completion: finish
                        )
                        .id(requestID)
                    }
                }
            #else
                .alert(L10n.pin, isPresented: $isPresented) {
                    SecureField(L10n.pin, text: $pin)

                    Button(L10n.done) {
                        finish(.success(pin))
                    }
                    Button(L10n.cancel, role: .cancel) {
                        finish(.failure(CancellationError()))
                    }
                    .tint(.red)
                } message: {
                    if let reason {
                        Text(reason)
                    }
                }
            #endif
                .onChange(of: isPresented) {
                    if !isPresented {
                        finish(.failure(CancellationError()))
                    }
            }
            .onDisappear {
                finish(.failure(CancellationError()))
            }
    }
}

#if os(tvOS)
private struct PinTextField: UIViewRepresentable {

    let isPresented: Bool
    let reason: String?
    // Starkfin: the PIN submits once it has this many digits; `nil` keeps Done.
    let expectedLength: Int?
    // Starkfin: the unlock prompt's check (NER-935), see `TextField.submitIfComplete`.
    let entryCheck: StarkfinPinEntryCheck?
    let completion: (Result<String, Error>) -> Void

    func makeUIView(context: Context) -> TextField {
        TextField()
    }

    func updateUIView(_ uiView: TextField, context: Context) {
        uiView.completion = completion
        uiView.placeholder = reason ?? L10n.pin
        // Starkfin: see `TextField.submitIfComplete`.
        uiView.expectedLength = expectedLength
        uiView.entryCheck = entryCheck
        uiView.isPresented = isPresented
        uiView.presentIfNeeded()
    }

    static func dismantleUIView(_ uiView: TextField, coordinator: ()) {
        uiView.isPresented = false
        uiView.completion = nil
        uiView.resignFirstResponder()
        uiView.clear()
    }

    final class TextField: UITextField, UITextFieldDelegate {

        var isPresented = false
        var completion: ((Result<String, Error>) -> Void)?
        // Starkfin: see `submitIfComplete`.
        var expectedLength: Int?
        // Starkfin: see `submitIfComplete`.
        var entryCheck: StarkfinPinEntryCheck?
        /// Starkfin: the digits typed so far. The field itself only shows a dot for each.
        private var digits = ""

        override init(frame: CGRect) {
            super.init(frame: frame)
            delegate = self
            // Starkfin: masked by `textField(_:shouldChangeCharactersIn:replacementString:)` instead of secure
            // entry. On the Apple TV, a secure field's keyboard ignored the number pad and showed the full keyboard.
            autocorrectionType = .no
            spellCheckingType = .no
            returnKeyType = .done
            textContentType = nil
            // Starkfin: PINs are digits only. The number pad shows on screen and on the iPhone remote's keyboard.
            keyboardType = .numberPad
            // Starkfin: a PIN of known length submits on its last digit.
            addTarget(self, action: #selector(submitIfComplete), for: .editingChanged)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            presentIfNeeded()
        }

        func presentIfNeeded() {
            textContentType = nil
            guard window != nil else { return }

            // Wait until SwiftUI has finished updating the presentation state.
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil else { return }

                if isPresented, !isFirstResponder {
                    // A second PIN request must wait for the previous text entry controller to dismiss.
                    var controller = window?.rootViewController
                    while let presented = controller?.presentedViewController {
                        controller = presented
                    }
                    if let transition = controller?.transitionCoordinator,
                       transition.animate(alongsideTransition: nil, completion: { [weak self] _ in
                           self?.presentIfNeeded()
                       })
                    {
                        return
                    }
                    becomeFirstResponder()
                    // Starkfin: the first keyboard a launch presents ignores `keyboardType` and shows the full
                    // keyboard; reloading applies the number pad. Later keyboards already show it.
                    reloadInputViews()
                } else if !isPresented {
                    resignFirstResponder()
                    clear()
                }
            }
        }

        /// Starkfin: forgets the digits and the dots.
        func clear() {
            digits = ""
            text = nil
        }

        // Starkfin: keeps the digits and shows a dot for each, dropping anything that isn't a digit (letters
        // typed or pasted from a phone) and any digit past the PIN's length. The dots line up one-to-one with
        // the digits, so an edit's range applies to both.
        func textField(
            _ textField: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            let newDigits = (digits as NSString).replacingCharacters(in: range, with: string)
            guard PinRules.accepts(newDigits, expectedLength: expectedLength) else { return false }

            digits = newDigits
            textField.text = String(repeating: "•", count: digits.count)
            sendActions(for: .editingChanged)
            return false
        }

        // Starkfin: the last digit submits, once. Clearing `isPresented` first keeps the resign's
        // `textFieldDidEndEditing` from completing again. A checked prompt (`entryCheck`, the profile lock's
        // unlock prompt) decides after each digit instead: keep typing, submit, or close with an error (a wrong
        // unlock PIN closes it with the wrong-PIN message, NER-948). No check returns `.clear` now.
        @objc
        private func submitIfComplete() {
            guard isPresented else { return }

            if let entryCheck {
                switch entryCheck.outcome(digits) {
                case .keepTyping:
                    return
                case .clear:
                    clear()
                case .accept:
                    finish(.success(digits))
                case let .fail(error):
                    finish(.failure(error))
                }
                return
            }

            guard PinRules.isComplete(digits, expectedLength: expectedLength) else { return }

            finish(.success(digits))
        }

        /// Starkfin: closes the prompt with `result`, once.
        private func finish(_ result: Result<String, Error>) {
            isPresented = false
            resignFirstResponder()
            clear()
            completion?(result)
        }

        func textFieldDidEndEditing(_ textField: UITextField, reason: UITextField.DidEndEditingReason) {
            guard isPresented else { return }

            let result: Result<String, Error> = if reason == .committed {
                .success(digits)
            } else {
                .failure(CancellationError())
            }

            isPresented = false
            clear()
            completion?(result)
        }
    }
}
#endif

#if os(tvOS)
extension Character {

    /// Starkfin: an ASCII 0–9, the only characters a PIN may contain.
    var isStarkfinPinDigit: Bool {
        ("0" ... "9").contains(self)
    }
}
#endif
