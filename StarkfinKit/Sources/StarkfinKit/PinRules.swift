//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// A PIN's length. A prompt for a PIN of known length submits on its last digit.
///
/// Every new or changed PIN is 4 digits (owner, 15 Nov): there's no length choice. `.six` only recognises an
/// older stored PIN, which keeps working until it's changed.
public enum PinLength: Int, Sendable {

    case four = 4
    case six = 6

    /// Every new PIN's length.
    public static let `default`: PinLength = .four

    /// The length of a stored PIN. `nil` for a missing PIN or an older one that isn't 4 or 6 digits:
    /// its prompt keeps the manual Done step.
    public init?(storedPin: String?) {
        guard let storedPin, storedPin.allSatisfy(PinRules.isDigit) else { return nil }

        self.init(rawValue: storedPin.count)
    }
}

/// What a PIN prompt accepts, when it submits on its own, and its text.
public enum PinRules {

    public static let confirmPrompt = "Enter it again to confirm"
    public static let mismatchMessage = "The PINs didn't match. Nothing was saved."

    public static let newPinPrompt = "Enter a \(PinLength.default.rawValue)-digit PIN"

    /// A Full profile setting another profile's PIN, on its page in Settings > Profiles.
    public static func newPinPrompt(for username: String) -> String {
        "\(newPinPrompt) for \(username)"
    }

    /// Whether the field may hold `text`: ASCII digits only, and no more than `expectedLength` of them.
    public static func accepts(_ text: String, expectedLength: Int?) -> Bool {
        guard text.allSatisfy(isDigit) else { return false }
        guard let expectedLength else { return true }

        return text.count <= expectedLength
    }

    /// Whether `text` is a whole PIN, so the prompt submits without Done. Never without a known length.
    public static func isComplete(_ text: String, expectedLength: Int?) -> Bool {
        guard let expectedLength else { return false }

        return text.count == expectedLength && text.allSatisfy(isDigit)
    }

    /// A new PIN is saved only when both entries are the same.
    public static func confirmationMatches(_ pin: String, _ confirmation: String) -> Bool {
        pin == confirmation
    }

    static func isDigit(_ character: Character) -> Bool {
        ("0" ... "9").contains(character)
    }
}

/// The dots a PIN prompt shows, and what VoiceOver says for them (Starkfin for iOS, final fix round B2).
///
/// Every prompt starts with 4 empty slots, and each digit past 4 adds a dot. A new PIN's label gives the total
/// (it's always 4 digits); a prompt for an existing PIN says only how many digits are entered. Nothing here comes
/// from a stored PIN: a stored PIN's length is never shown or said.
public struct PinDots: Equatable, Sendable {

    public let digitCount: Int
    public let isNewPin: Bool

    public init(digitCount: Int, isNewPin: Bool) {
        self.digitCount = digitCount
        self.isNewPin = isNewPin
    }

    /// Empty and filled slots together.
    public var slots: Int {
        max(PinLength.default.rawValue, digitCount)
    }

    public var accessibilityLabel: String {
        if isNewPin {
            return "PIN, \(digitCount) of \(PinLength.default.rawValue) digits"
        }

        switch digitCount {
        case 0: return "PIN, no digits entered"
        case 1: return "PIN, 1 digit entered"
        default: return "PIN, \(digitCount) digits entered"
        }
    }
}
