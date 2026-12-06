//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinPinPrompt.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation

/// What a PIN prompt is for. A PIN of known length submits on its last digit, without Done.
/// A new PIN is asked for twice and only used if both entries match (`WithLocalUserAuthentication`).
enum StarkfinPinPrompt: Sendable {

    /// Checks a stored PIN. `length` is `nil` for an older PIN that isn't 4 or 6 digits: it keeps Done.
    case existing(length: PinLength?)
    /// Sets a new PIN, always 4 digits (owner, 15 Nov). `title` replaces the first prompt's "Enter a 4-digit
    /// PIN", to say whose PIN it is (another profile's, or the Lock PIN); the confirmation prompt stays the same.
    case new(title: String? = nil)
    /// Checks the digits as they're typed (`StarkfinPinEntryCheck`): the profile lock's unlock prompt,
    /// which takes any of several PINs (NER-935).
    case checked(StarkfinPinEntryCheck)

    /// Set while `LocalUserAuthenticationAction(policy:reason:pinPrompt:)` runs, for the PIN prompts it shows.
    @TaskLocal
    static var current: StarkfinPinPrompt?

    /// Checks `user`'s stored PIN.
    static func existing(_ user: UserState) -> StarkfinPinPrompt {
        .existing(length: user.starkfinPinLength)
    }

    /// The prompt submits once it has this many digits, or takes no more than this for a checked prompt.
    /// `nil` keeps Done.
    var expectedLength: Int? {
        switch self {
        case let .existing(length): length?.rawValue
        case .new: PinLength.default.rawValue
        case let .checked(check): check.maxLength
        }
    }

    /// A checked prompt's check.
    var entryCheck: StarkfinPinEntryCheck? {
        guard case let .checked(check) = self else { return nil }

        return check
    }
}

/// What a checked PIN prompt does with the digits typed so far (`StarkfinPinPrompt.checked`).
enum StarkfinPinEntryOutcome {

    case keepTyping
    /// Submits the digits.
    case accept
    /// Clears the digits and stays open for another try.
    case clear
    /// Closes the prompt with this error, such as a wrong-PIN wait.
    case fail(Error)
}

/// Decides, digit by digit, what a checked PIN prompt does. Called by the text field on the main actor.
struct StarkfinPinEntryCheck: Sendable {

    /// The field takes no more digits than this.
    let maxLength: Int
    let outcome: @MainActor @Sendable (String) -> StarkfinPinEntryOutcome
}

extension UserState {

    /// The stored PIN's length, read from the keychain (`UserState.pin` asserts when there's none).
    var starkfinPinLength: PinLength? {
        PinLength(storedPin: Container.shared.keychainService().get("\(id)-pin"))
    }
}

extension LocalUserAuthenticationAction {

    /// `callAsFunction(policy:reason:)`, with `pinPrompt` saying how a PIN prompt behaves.
    func callAsFunction(
        policy: LocalUserAccessPolicy,
        reason: String?,
        pinPrompt: StarkfinPinPrompt
    ) async throws -> EvaluatedLocalUserAccessPolicy {
        try await StarkfinPinPrompt.$current.withValue(pinPrompt) {
            try await action(policy, reason)
        }
    }
}

extension StarkfinPinEntryCheck {

    /// A household PIN (household profiles spec 5): 4 digits, the 4th submits (owner, 15 Nov). Done with fewer
    /// does nothing (`LocalUserAuthenticationAction.starkfinServerPin`).
    static let serverPin = StarkfinPinEntryCheck(maxLength: HouseholdPinRules.length) { digits in
        HouseholdPinRules.submitsOnDigit(digits) ? .accept : .keepTyping
    }
}

@MainActor
extension LocalUserAuthenticationAction {

    /// A household PIN on the number keyboard (`StarkfinPinEntryCheck.serverPin`): 4 digits. Done with
    /// fewer does nothing (ruling P1): the prompt opens again, nothing is sent to the server and no
    /// wrong PIN is counted. Throws `CancellationError` on Cancel.
    func starkfinServerPin(reason: String) async throws -> String {
        while true {
            let evaluatedPolicy: EvaluatedLocalUserAccessPolicy
            do {
                evaluatedPolicy = try await self(policy: .requirePin, reason: reason, pinPrompt: .checked(.serverPin))
            } catch let error as ErrorMessage where error == ErrorMessage(L10n.invalidPin) {
                // `WithLocalUserAuthentication` refuses fewer than 4 digits with this error: ask again.
                continue
            }

            guard let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin else {
                throw ErrorMessage(L10n.unknownError)
            }

            if HouseholdPinRules.isValid(pin) {
                return pin
            }
        }
    }
}
