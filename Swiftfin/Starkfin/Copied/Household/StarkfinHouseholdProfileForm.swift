//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdProfileForm.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import StarkfinKit
import SwiftUI

extension LibraryChoice {

    /// Whether `id`'s library is on.
    func includes(_ id: String) -> Bool {
        switch self {
        case .all: true
        case let .only(ids): ids.contains { HouseholdRules.sameID($0, id) }
        }
    }
}

/// A cancelled task or request is not an error to show (the form was left, or a newer call replaced it).
func starkfinIsCancellation(_ error: Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled
}

// MARK: - Pieces shared with the edit form (plan P18)

/// A household profile's new PIN: 4 digits (owner, 15 Nov), entered twice on the system number keyboard. It is
/// only returned: Homestead keeps it, never this TV.
enum StarkfinHouseholdPin {

    /// Throws `CancellationError` on Cancel.
    @MainActor
    static func ask(
        profileName: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> String {
        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        let evaluatedPolicy = try await authenticationAction(
            policy: .requirePin,
            reason: nil,
            pinPrompt: .new(title: PinRules.newPinPrompt(for: profileName))
        )
        guard let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin, HouseholdPinRules.isValid(pin) else {
            throw ErrorMessage(L10n.unknownError)
        }

        return pin
    }
}

// iOS: the Libraries and Age limit sections and the form itself are screens, rewritten for touch in
// Swiftfin/Starkfin/Screens/StarkfinHouseholdFormSections.swift and StarkfinHouseholdNewProfileForm.swift.
