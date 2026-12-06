//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// TODO: use _UIHostingView for button animation workaround?
//       - have a nice animation for toggle

/// - Note: Do not use this view directly.
/// Use `SecureField.init(_:text:maskToggle)` instead
struct _UnmaskSecureField: PlatformViewRepresentable {

    private var submitAction: () -> Void
    private let text: Binding<String>
    private let title: String

    init(
        _ title: String,
        text: Binding<String>
    ) {
        self.text = text
        self.title = title
        self.submitAction = {}
    }

    func makeUIView(context: Context) -> UITextField {

        let textField = UITextField()
        textField.font = context.environment.font?.uiFont ?? UIFont.preferredFont(forTextStyle: .body)
        textField.adjustsFontForContentSizeCategory = true
        textField.isSecureTextEntry = true
        textField.keyboardType = .asciiCapable
        textField.placeholder = title
        // Starkfin: VoiceOver names the field by its title, not only its placeholder (NER-980).
        textField.accessibilityLabel = title
        textField.text = text.wrappedValue
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textDidChange),
            for: .editingChanged
        )
        // Starkfin: AutoFill, paste and dictation needn't send `.editingChanged`; this field's text-change
        // notification updates the binding too (NER-980).
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.textDidChange),
            name: UITextField.textDidChangeNotification,
            object: textField
        )

        let button = UIButton(type: .custom)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(
            context.coordinator,
            action: #selector(Coordinator.buttonPressed),
            for: .touchUpInside
        )
        button.setImage(
            UIImage(systemName: "eye.fill"),
            for: .normal
        )
        // Starkfin: the eye says what it does (NER-980).
        button.accessibilityLabel = "Show password"

        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: 50),
            button.widthAnchor.constraint(equalToConstant: 50),
        ])

        textField.rightView = button
        textField.rightViewMode = .always

        context.coordinator.button = button
        context.coordinator.submitAction = submitAction
        context.coordinator.textField = textField
        context.coordinator.textDidChange()
        context.coordinator.textBinding = text

        textField.delegate = context.coordinator

        return textField
    }

    func updateUIView(_ textField: UITextField, context: Context) {
        if text.wrappedValue != textField.text {
            textField.text = text.wrappedValue
        }

        context.coordinator.submitAction = submitAction
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator: NSObject, UITextFieldDelegate {

        weak var button: UIButton?
        weak var textField: UITextField?
        var textBinding: Binding<String> = .constant("")
        var submitAction: () -> Void = {}

        @objc
        func buttonPressed() {
            guard let textField else { return }

            textField.toggleSecureEntry()

            let eye = textField.isSecureTextEntry ? "eye.fill" : "eye.slash"
            button?.setImage(UIImage(systemName: eye), for: .normal)
            // Starkfin: the eye's label follows its state (NER-980).
            button?.accessibilityLabel = textField.isSecureTextEntry ? "Show password" : "Hide password"
        }

        @objc
        func textDidChange() {
            guard let textField, let text = textField.text else { return }

            button?.isEnabled = !text.isEmpty

            // Starkfin: called from both `.editingChanged` and the text-change notification; write only a changed
            // value (NER-980).
            if textBinding.wrappedValue != text {
                textBinding.wrappedValue = text
            }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            submitAction()
            return true
        }
    }
}

extension _UnmaskSecureField {

    func onSubmit(_ action: @escaping () -> Void) -> some View {
        copy(modifying: \.submitAction, with: action)
    }
}

private extension UITextField {

    // https://stackoverflow.com/a/48115361
    func toggleSecureEntry() {

        isSecureTextEntry.toggle()

        if let existingText = text, isSecureTextEntry {
            deleteBackward()

            if let textRange = textRange(from: beginningOfDocument, to: endOfDocument) {
                replace(textRange, withText: existingText)
            }
        }

        if let existingSelectedTextRange = selectedTextRange {
            selectedTextRange = nil
            selectedTextRange = existingSelectedTextRange
        }
    }
}
