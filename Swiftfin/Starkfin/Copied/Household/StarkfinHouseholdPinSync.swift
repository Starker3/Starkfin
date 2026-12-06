//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdPinSync.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import JellyfinAPI
import StarkfinKit

/// A household main account's PIN is the household PIN (spec 5, owner, 15 Nov): one PIN, with one value. When
/// the main account sets or changes it here, the change goes to Homestead first, as an update on itself, and
/// this TV's copy changes only once Homestead has accepted it. If Homestead refuses it or can't be reached,
/// nothing changes. While the household has profiles, it can't be removed. Nothing here is ever logged: not
/// the PIN, the old PIN or the household PIN.
@MainActor
enum StarkfinHouseholdPinSync {

    private struct Target {
        let client: HomesteadClient
        let main: HouseholdMember
    }

    /// `user` changes its own PIN to `newPin` (`nil` removes it), after confirming `confirmed`, in the order
    /// `HouseholdPinSyncRules.perform` sets out (tested in StarkfinKit):
    /// - a household main whose sign-in isn't refused, not an administrator or a household profile (P5) changes
    ///   it on Homestead first, and `applyOnThisTV` makes the same change here only once Homestead has accepted;
    /// - a household main whose sign-in is refused, or whose client is missing, changes nothing (fix round 1, M1);
    /// - any other account just runs `applyOnThisTV`, as before (owner rule 1).
    /// A household's PIN can't be removed while it has profiles. Throws a message, with nothing changed, and
    /// `CancellationError` when the current household PIN's prompt was cancelled.
    static func changeMainPin(
        _ user: UserState,
        confirmed: ConfirmedMainPin,
        newPin: String?,
        authenticationAction: LocalUserAuthenticationAction?,
        applyOnThisTV: () throws -> Void
    ) async throws {
        let isAdministrator = user.data.policy?.isAdministrator == true

        // Straight after a first sign-in the quiet check may still be running.
        if !user.starkfinIsHouseholdProfile, !isAdministrator, StarkfinHouseholdStore.server(for: user) != nil,
           StarkfinHouseholdStore.record(for: user.id) == nil
        {
            await StarkfinHouseholdStore.refresh(accountID: user.id)
        }

        let record = StarkfinHouseholdStore.record(for: user.id)

        if newPin == nil, !HouseholdOpenPinRules.allowsRemovingPin(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: user.starkfinIsHouseholdProfile
        ) {
            throw ErrorMessage(HouseholdCopy.householdPinRequired)
        }

        var route = HouseholdPinSyncRules.route(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: user.starkfinIsHouseholdProfile
        )
        let target = route == .homesteadFirst ? target(for: user, record: record) : nil
        if route == .homesteadFirst, target == nil {
            route = .refuse
        }

        // A household PIN kept from the grace in Settings wasn't just matched by Homestead: a refusal asks for the
        // current one, as usual (owner, 16 Nov).
        let confirmed = StarkfinPinGrace.wasReused(for: user) ? confirmed.pin.map(ConfirmedMainPin.thisTV) ?? confirmed : confirmed

        try await perform(
            newPin,
            route: route,
            target: target,
            for: user,
            confirmed: confirmed,
            authenticationAction: authenticationAction,
            applyOnThisTV: applyOnThisTV
        )
    }

    /// A household PIN where there's none yet (owner, 15 Nov): before a change that needs it, or Yes to the
    /// question with no PIN yet. Its explanation first, then a 4-digit PIN entered twice, set on Homestead first
    /// and then on this TV. Returns the PIN. Throws `CancellationError` on Cancel, and a message when it
    /// couldn't be set (nothing changed).
    static func setHouseholdPin(of user: UserState, authenticationAction: LocalUserAuthenticationAction?) async throws -> String {
        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        let choice = await StarkfinAlert.choose(
            title: HouseholdCopy.householdPinTitle,
            // iOS: "a locked iPhone/iPad", not a locked TV (plan ruling R7).
            message: StarkfinDevice.wording(HouseholdCopy.householdPinExplanation),
            actions: [HouseholdCopy.setHouseholdPin],
            cancel: L10n.cancel
        )
        switch choice {
        case .action(0):
            break
        case .notShown:
            throw ErrorMessage(L10n.unknownError)
        default:
            throw CancellationError()
        }

        let evaluatedPolicy = try await authenticationAction(
            policy: .requirePin,
            reason: nil,
            pinPrompt: .new(title: HouseholdCopy.newHouseholdPinPrompt)
        )
        guard let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin, HouseholdPinRules.isValid(pin) else {
            throw ErrorMessage(L10n.unknownError)
        }

        try await sendToHomesteadFirst(pin, of: user, authenticationAction: authenticationAction) {
            StarkfinProfileStore.setPin(pin, of: user)
        }
        return pin
    }

    /// The first household profile with a PIN only on this TV (fix round 1, I2): the PIN just confirmed here goes
    /// to Homestead before the profile is created, so a household never has profiles without a PIN there.
    /// Throws a message, and the profile isn't created, when Homestead didn't take it.
    static func sendThisTVPinFirst(_ pin: String, of user: UserState, authenticationAction: LocalUserAuthenticationAction?) async throws {
        try await sendToHomesteadFirst(pin, of: user, authenticationAction: authenticationAction) {}
    }

    /// `pin` as a household PIN where Homestead has none yet (a main that may have no profiles yet), then
    /// `applyOnThisTV`.
    private static func sendToHomesteadFirst(
        _ pin: String,
        of user: UserState,
        authenticationAction: LocalUserAuthenticationAction?,
        applyOnThisTV: () throws -> Void
    ) async throws {
        guard !user.starkfinIsHouseholdProfile,
              user.data.policy?.isAdministrator != true,
              let record = StarkfinHouseholdStore.record(for: user.id),
              record.canManage
        else {
            throw ErrorMessage(HouseholdCopy.cannotOpenHere)
        }
        guard !record.mainSignInRefused, let target = target(for: user, record: record) else {
            throw ErrorMessage("\(HouseholdCopy.signInAgainFirst(main: user.username)).")
        }

        try await perform(
            pin,
            route: .homesteadFirst,
            target: target,
            for: user,
            confirmed: .notAsked,
            authenticationAction: authenticationAction,
            applyOnThisTV: applyOnThisTV
        )
    }

    /// The main's row and client.
    private static func target(for user: UserState, record: HouseholdRecord?) -> Target? {
        guard let main = record?.main,
              let server = StarkfinHouseholdStore.server(for: user),
              let client = HomesteadClient(account: user, server: server)
        else { return nil }

        return Target(client: client, main: main)
    }

    /// `HouseholdPinSyncRules.perform` with Homestead's `/update` on the main itself. A 400 asks for the current
    /// household PIN once, only when the PIN confirmed wasn't Homestead's own match. The record is refreshed
    /// afterwards, and after a failure too, so a stale cached record isn't kept for the next try.
    private static func perform(
        _ newPin: String?,
        route: HouseholdPinChangeRoute,
        target: Target?,
        for user: UserState,
        confirmed: ConfirmedMainPin,
        authenticationAction: LocalUserAuthenticationAction?,
        applyOnThisTV: () throws -> Void
    ) async throws {
        do {
            try await HouseholdPinSyncRules.perform(
                route: route,
                confirmed: confirmed,
                mainName: user.username,
                send: { currentPin in
                    guard let target else { return .unreachable }

                    let answer = try await update(
                        target,
                        newPin: newPin,
                        masterPin: currentPin ?? HouseholdPinSyncRules.masterPin(confirmed: confirmed, serverHasPin: target.main.hasPin)
                    )
                    // A refused PIN ends the account's grace in Settings (owner, 16 Nov).
                    if case .refused(status: 400, _) = answer {
                        StarkfinPinGrace.serverRefused(accountID: user.id)
                    }
                    return answer
                },
                askCurrentPin: {
                    guard let authenticationAction else { throw ErrorMessage(HouseholdCopy.householdPinNotChanged) }

                    return try await authenticationAction.starkfinServerPin(reason: HouseholdCopy.currentHouseholdPinPrompt)
                },
                applyOnThisTV: applyOnThisTV
            )
        } catch let failure as HouseholdPinFailure {
            await StarkfinHouseholdStore.refresh(accountID: user.id)
            throw ErrorMessage(failure.message)
        }

        if route == .homesteadFirst {
            await StarkfinHouseholdStore.refresh(accountID: user.id)
        }
    }

    /// Homestead's answer. Throws only `CancellationError` (the screen was left).
    private static func update(_ target: Target, newPin: String?, masterPin: String?) async throws -> HouseholdPinChangeAnswer {
        do {
            try await target.client.update(HouseholdPinRules.mainPinUpdate(main: target.main, newPin: newPin, masterPin: masterPin))
            return .accepted
        } catch {
            guard !starkfinIsCancellation(error) else { throw CancellationError() }

            if let refused = error as? HomesteadHTTPError {
                return .refused(status: refused.status, body: refused.message)
            }
            return .unreachable
        }
    }

    /// "Make this a household" (spec 6): once a profile has been created, the main account's PIN on this TV
    /// goes to Homestead, so the household has one parent PIN. Run after every create, so a sync that failed is
    /// tried again with the next profile. Nothing happens without a PIN here, or when Homestead already has one
    /// (it was the `masterPin` the create just accepted, so it's the same PIN). Like `changeMainPin`, only
    /// for a non-administrator main account with a profile, its sign-in not refused (ruling P5). Throws a
    /// message when Homestead wasn't updated; the profile was created either way.
    static func profileCreated(for user: UserState) async throws {
        guard !user.starkfinIsHouseholdProfile,
              user.data.policy?.isAdministrator != true,
              user.starkfinHasPin,
              let localPin = Container.shared.keychainService().get("\(user.id)-pin"), !localPin.isEmpty,
              let server = StarkfinHouseholdStore.server(for: user),
              let record = StarkfinHouseholdStore.record(for: user.id),
              // A profile was just created, so it's a household even if the refresh after it didn't answer.
              record.canManage,
              !record.mainSignInRefused,
              let main = record.main,
              !main.hasPin
        else { return }

        // A leftover 6-digit PIN can't be the household's: Homestead takes only 4 digits (owner, 15 Nov). Changing
        // it here, to 4 digits, syncs it.
        guard HouseholdPinRules.isValid(localPin), let client = HomesteadClient(account: user, server: server) else {
            throw ErrorMessage(HouseholdCopy.mainPinNotSetForHousehold)
        }

        do {
            try await client.update(HouseholdPinRules.mainPinUpdate(main: main, newPin: localPin, masterPin: nil))
        } catch {
            // Cancelled (the form was left): passed on as it is, so it stays silent.
            guard !starkfinIsCancellation(error) else { throw error }

            await StarkfinHouseholdStore.refresh(accountID: user.id)
            throw ErrorMessage(HouseholdCopy.mainPinNotSetForHousehold)
        }

        await StarkfinHouseholdStore.refresh(accountID: user.id)
    }
}

extension HouseholdCopy {

    static let mainPinNotSetForHousehold = "The profile was added, but your household PIN isn't on the server yet. Change your household PIN to try again."
}
