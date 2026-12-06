//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdManager.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import StarkfinKit

/// The main account's PIN for a Homestead change, and where it came from (owner, 16 Nov; fix round 1, M1).
struct HouseholdMasterPin {

    /// `nil` when the main account has none.
    let pin: String?
    let source: KeptPinSource
}

/// Managing a household (spec 4a, 6). Homestead allows it only with the main account's own sign-in, and asks
/// for the main account's PIN (`masterPin`) on every create, update and delete.
@MainActor
enum StarkfinHouseholdManager {

    struct Household {
        let main: UserState
        let server: ServerState
        let client: HomesteadClient
        let record: HouseholdRecord
    }

    /// The main account `mainID`, with its server, its stored sign-in's client and its household.
    /// Administrator accounts have no `main` in their record, so `canManage` is false for them (D15).
    static func household(mainID: String) throws -> Household {
        guard let main = StarkfinProfileStore.users.first(where: { HouseholdRules.sameID($0.id, mainID) }),
              !main.starkfinIsHouseholdProfile,
              let server = StarkfinHouseholdStore.server(for: main),
              let record = StarkfinHouseholdStore.record(for: main.id),
              record.canManage
        else {
            throw ErrorMessage(HouseholdCopy.cannotOpenHere)
        }
        guard let client = HomesteadClient(account: main, server: server) else {
            throw ErrorMessage("\(HouseholdCopy.signInAgainFirst(main: main.username)).")
        }

        return Household(main: main, server: server, client: client, record: record)
    }

    /// The main account's PIN for `masterPin` (plan D4):
    /// - a household main with a PIN on Homestead: checked there with `/verify-pin`, the PIN on this TV
    ///   following it, or the PIN on this TV with no answer (`StarkfinHouseholdMainPin`, owner, 15 Nov);
    /// - otherwise, this TV has it: asked at its length and checked here, under the same wrong-PIN limit as
    ///   opening the main account (spec 4a);
    /// - only Homestead has it: asked on the household PIN keyboard (4 digits, fewer is never sent), and
    ///   Homestead checks it;
    /// - none anywhere: a household PIN is set first (`StarkfinHouseholdOpenPin.prepareChange`), so `nil`, with
    ///   nothing asked, is left only for an account that isn't a household main.
    /// Throws `CancellationError` on Cancel. The PIN is never logged, and stored only as the main account's own
    /// PIN on this TV after the server matched it. It comes with where it came from (`KeptPinSource`), so a
    /// refusal is handled by how it was got, not by the grace as it stands later (owner, 16 Nov; fix round 1).
    static func masterPin(
        of main: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> HouseholdMasterPin {
        // A household needs a PIN (owner, 15 Nov): with none yet, here or on Homestead, one is set first (the
        // first profile included), and it stands for this change. The open question is asked once. A PIN just
        // set on Homestead in Settings starts the grace, as a typed and checked one does (owner, 16 Nov).
        let promptKind = StarkfinPinGrace.kind
        if let newPin = try await StarkfinHouseholdOpenPin.prepareChange(
            by: main,
            managesHousehold: true,
            authenticationAction: authenticationAction
        ) {
            StarkfinPinGrace.confirmed(.server(newPin), for: main, askedAs: promptKind)
            return HouseholdMasterPin(pin: newPin, source: .asked)
        }

        // Skipped prompts below are counted, so the PIN returned says whether it came from the grace.
        let reusesBefore = StarkfinPinGrace.reuseCount
        func checked(_ pin: String?) -> HouseholdMasterPin {
            HouseholdMasterPin(pin: pin, source: StarkfinPinGrace.reuseCount != reusesBefore ? .keptFromGrace : .asked)
        }

        // A household main account's PIN follows the server (owner, 15 Nov): checked there first, so the
        // `masterPin` sent is the server's.
        if let pin = try await StarkfinHouseholdMainPin.confirmIfFollowsServer(
            main,
            reason: reason,
            authenticationAction: authenticationAction
        ) {
            return checked(pin)
        }

        let localPin = main.starkfinHasPin ? Container.shared.keychainService().get("\(main.id)-pin") : nil
        let serverHasPin = StarkfinHouseholdStore.record(for: main.id)?.main?.hasPin ?? false

        // The first household profile (fix round 1, I2): the household PIN is on Homestead before the profile is
        // created. One set on the web is asked for and checked there; one only on this TV is confirmed here and
        // sent first.
        switch HouseholdOpenPinRules.firstProfilePinStep(
            record: StarkfinHouseholdStore.record(for: main.id),
            isAdministrator: main.data.policy?.isAdministrator == true,
            isHouseholdProfile: main.starkfinIsHouseholdProfile,
            hasLocalPin: localPin?.isEmpty == false
        ) {
        case .askServerPin:
            return try await serverPin(of: main, reason: reason, authenticationAction: authenticationAction)

        case .sendThisTVPinFirst:
            guard let authenticationAction, let localPin else { throw ErrorMessage(L10n.unknownError) }

            _ = try await StarkfinPinLimit.askThisTVPin(of: main, reason: reason, authenticationAction: authenticationAction)

            // A leftover 6-digit PIN can't be the household's: Homestead takes only 4 digits.
            guard HouseholdPinRules.isValid(localPin) else {
                // iOS: names this iPhone or iPad, not the Apple TV (plan ruling R7).
                throw ErrorMessage(StarkfinDevice.wording(HouseholdCopy.mainPinNotFourDigits))
            }

            try await StarkfinHouseholdPinSync.sendThisTVPinFirst(localPin, of: main, authenticationAction: authenticationAction)
            return checked(localPin)

        case .setHouseholdPin, .asBefore:
            break
        }

        switch HouseholdFormRules.mainPinStep(localPin: localPin, serverHasPin: serverHasPin) {
        case .none:
            return HouseholdMasterPin(pin: nil, source: .asked)

        case .local:
            return try await checked(StarkfinPinLimit.askThisTVPin(of: main, reason: reason, authenticationAction: authenticationAction))

        case .serverOnly:
            return try await serverPin(of: main, reason: reason, authenticationAction: authenticationAction)
        }
    }

    /// A PIN only Homestead can check, asked on the household PIN keyboard. During the main's grace in Settings
    /// it's the PIN kept from it (owner, 16 Nov). One typed here starts the grace only once Homestead accepts
    /// it (`retryingKeptPin`), as nothing has checked it yet.
    private static func serverPin(
        of main: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> HouseholdMasterPin {
        if let pin = StarkfinPinGrace.reusePin(for: main) {
            return HouseholdMasterPin(pin: pin, source: .keptFromGrace)
        }
        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        let promptKind = StarkfinPinGrace.kind
        let pin = try await authenticationAction.starkfinServerPin(reason: reason)
        return HouseholdMasterPin(pin: pin, source: promptKind == .settings ? .askedUnchecked : .asked)
    }

    /// Runs `call` with `kept`, the main's PIN for a Homestead change. Any 400 ends the main's grace (not a
    /// wrong PIN for the limit). When the PIN refused was kept from the grace (changed on the web, say), the
    /// prompt shows as usual and `call` runs once more with the PIN typed (owner, 16 Nov, rule 6); any other
    /// refusal is the change's error. A typed PIN only Homestead could check starts the grace once accepted.
    /// Returns the PIN that worked.
    @discardableResult
    static func retryingKeptPin(
        _ kept: HouseholdMasterPin,
        of main: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?,
        _ call: (String?) async throws -> Void
    ) async throws -> HouseholdMasterPin {
        do {
            try await call(kept.pin)
            accepted(kept, of: main)
            return kept
        } catch where HomesteadClient.status(of: error) == 400 {
            StarkfinPinGrace.serverRefused(accountID: main.id)
            guard PinGraceRules.asksAgainAfterRefusal(kept.source) else { throw error }
        }

        let asked = try await masterPin(of: main, reason: reason, authenticationAction: authenticationAction)
        try await call(asked.pin)
        accepted(asked, of: main)
        return asked
    }

    private static func accepted(_ used: HouseholdMasterPin, of main: UserState) {
        guard PinGraceRules.startsGraceWhenAccepted(used.source), let pin = used.pin else { return }

        StarkfinPinGrace.confirmed(.server(pin), for: main, askedAs: .settings)
    }

    /// A refused Homestead call, or no answer, as the spec's plain message. Every other error (a wrong PIN here,
    /// a cancelled prompt, `StarkfinHouseholdOpenError`) passes through as it is.
    static func error(_ error: Error, mainName: String) -> Error {
        if let refused = error as? HomesteadHTTPError {
            return ErrorMessage(HouseholdFormRules.manageFailure(status: refused.status, body: refused.message, mainName: mainName))
        }
        if error is URLError {
            return ErrorMessage(HouseholdFormRules.manageFailure(status: nil, body: nil, mainName: mainName))
        }
        return error
    }
}
