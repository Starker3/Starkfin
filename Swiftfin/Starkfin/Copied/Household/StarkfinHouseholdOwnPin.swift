//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdOwnPin.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Foundation
import Logging
import StarkfinKit

extension UserState {

    /// A household profile's main account on this TV. `nil` for every other profile, or when it's gone.
    var starkfinHouseholdMain: UserState? {
        guard let mainID = starkfinHouseholdMainID else { return nil }

        return StarkfinHouseholdStore.accounts().first { HouseholdRules.sameID($0.id, mainID) }
    }

    /// A household profile's own PIN as its main account's list last said (`HouseholdLockRules.ownPin`). `nil`
    /// for every other profile, whose PIN is on this TV (`starkfinHasPin`).
    var starkfinHouseholdOwnPin: HouseholdOwnPin? {
        guard starkfinIsHouseholdProfile else { return nil }

        return HouseholdLockRules.ownPin(profileID: id, record: starkfinHouseholdMain.flatMap { StarkfinHouseholdStore.record(for: $0.id) })
    }

    /// Whether this profile has its own PIN to ask for (`HouseholdMainPinRules.asksOwnPin`): a household main's
    /// household PIN on the server, even before this TV has it, or its PIN on this TV. Every other account: its
    /// PIN on this TV (`starkfinHasPin`). A household profile has no such PIN (`starkfinHouseholdOwnPin`).
    var starkfinHasOwnPin: Bool {
        HouseholdMainPinRules.asksOwnPin(
            record: StarkfinHouseholdStore.record(for: id),
            isAdministrator: data.policy?.isAdministrator == true,
            isHouseholdProfile: starkfinIsHouseholdProfile,
            hasLocalPin: starkfinHasPin
        ) ?? starkfinHasPin
    }

    /// Whether opening this profile on Who's Watching asks for a PIN, which is when its lock badge shows
    /// (`HouseholdOpenPinRules.asksPinOnOpen`): a household main only with its switch on (owner, 15 Nov),
    /// every other account whenever its PIN on this TV is asked for.
    var starkfinAsksPinOnOpen: Bool {
        HouseholdOpenPinRules.asksPinOnOpen(
            record: StarkfinHouseholdStore.record(for: id),
            isAdministrator: data.policy?.isAdministrator == true,
            isHouseholdProfile: starkfinIsHouseholdProfile,
            hasLocalPin: starkfinHasPin,
            switchOn: starkfinOpensWithPin
        )
    }

    /// Whether the profile is asked for its own PIN before a protected change: its PIN on this TV, or for a
    /// household profile its PIN on the server, or one that can't be checked now (final review I1). A household
    /// main account with a PIN on the server is asked even before this TV has it, whatever its switch says
    /// (owner, 15 Nov).
    var starkfinAsksOwnPin: Bool {
        starkfinHouseholdOwnPin.map(HouseholdLockRules.ownPinIsAsked) ?? starkfinHasOwnPin
    }

    /// "· PIN" beside the profile in Settings > Profiles: whether it has its own PIN (`starkfinHasOwnPin`), or
    /// for a household profile its PIN on the server (final review M9).
    var starkfinShowsPin: Bool {
        guard let ownPin = starkfinHouseholdOwnPin else { return starkfinHasOwnPin }
        guard case .server = ownPin else { return false }

        return true
    }
}

/// A signed-in household profile's own PIN, before a protected change (final review I1): turning the wrong-PIN
/// limit off, changing or removing the Lock PIN, making another profile Full or deleting one, or turning a lock
/// on. Its PIN is on Homestead, so it's checked there with `/verify-pin` and the main account's stored sign-in,
/// the same check the unlock prompt makes (spec 5). Only `/switch` ever opens the profile (owner rule 2).
///
/// - It's asked on the household PIN keyboard (`starkfinServerPin`): 4 digits, fewer is never sent (P1).
/// - A miss counts as a wrong PIN under the wrong-PIN limit, on the profile's own count, as for a PIN on this
///   TV. It's counted before the server is asked (as the unlock prompt does, Part 2 N1); a match clears it, and
///   no answer takes it back (owner, 15 Nov).
/// - It fails closed: no answer, a refusal, or a profile that can't be checked means the change doesn't happen.
///
/// Neither the PIN nor Homestead's answer is ever logged.
@MainActor
enum StarkfinHouseholdOwnPin {

    private static let logger = Logger.swiftfin()

    /// Returns once the PIN is confirmed, or straight away when the profile has none. Throws the message for
    /// a wrong PIN, a wait or a check that couldn't be made, or `CancellationError` on Cancel.
    static func confirm(
        _ user: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws {
        guard let main = user.starkfinHouseholdMain, let server = StarkfinHouseholdStore.server(for: main) else {
            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
        }

        // The cached list may be days old: a PIN set or removed on another device since. No answer keeps the
        // cache, which then decides.
        await StarkfinHouseholdStore.refresh(accountID: main.id)

        let profileID: String
        switch HouseholdLockRules.ownPin(profileID: user.id, record: StarkfinHouseholdStore.record(for: main.id)) {
        case .noPin:
            return
        case .unavailable:
            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
        case let .server(id):
            profileID = id
        }

        // A Settings prompt during the profile's grace is skipped (owner, 16 Nov).
        if StarkfinPinGrace.reuse(for: user) != nil {
            return
        }

        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        try checkNotLockedOut(user)

        let promptKind = StarkfinPinGrace.kind
        let pin = try await authenticationAction.starkfinServerPin(reason: reason)

        // A wait that started while the prompt was open still applies.
        try checkNotLockedOut(user)

        guard let client = HomesteadClient(account: main, server: server) else {
            StarkfinHouseholdStore.markSignInRefused(mainID: main.id)
            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
        }

        // Counted before the server is asked: counted after, a force-quit during the up-to-15 s wait would try
        // PINs without limit. A match clears it, and no answer takes it back. This is the only count for this PIN.
        let miss = StarkfinPinLimit.recordMiss(ownerID: user.id)

        let status: Int?
        do {
            try await client.verifyPin(profileID: profileID, pin: pin)
            status = 200
        } catch {
            guard !starkfinIsCancellation(error) else { throw CancellationError() }

            status = HomesteadClient.status(of: error)
        }

        let check = HouseholdLockRules.ownPinCheck(status: status)
        if check == .match {
            StarkfinPinLimit.reset(user)
            StarkfinPinGrace.confirmed(.server(pin), for: user, askedAs: promptKind)
            return
        }

        // No answer (owner, 15 Nov): this PIN is only checked on the server, so the miss is taken back, with any
        // wait it started. So is Homestead's own limit (429, NER-977), which didn't check it either. A wrong PIN
        // or a refusal stays counted.
        if HouseholdLockRules.takesBackOwnPinMiss(check) {
            StarkfinPinLimit.takeBack(miss)
        }

        // Only the status: a refusal's body is Homestead's and stays out of the log.
        logger.info(
            "A household profile's own PIN wasn't confirmed",
            metadata: ["status": .string(status.map(String.init) ?? "no answer")]
        )

        if check == .refused {
            // The main account's sign-in or the profile went: the list says which.
            await StarkfinHouseholdStore.refresh(accountID: main.id)
        }

        switch check {
        case .tooMany:
            // Homestead's wait, not this TV's: it never shows or extends this TV's wait (NER-977).
            throw ErrorMessage(HouseholdCopy.tooManyPins)

        case .wrong:
            // The wait as it stands after any take-back (fix round 1, M2).
            try checkNotLockedOut(user)
            throw ErrorMessage(L10n.incorrectPinForUser(user.username))

        case .match, .refused, .unreachable:
            try checkNotLockedOut(user)
            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
        }
    }

    /// The wait message while the profile is waiting out the wrong-PIN limit. `StarkfinPinLimit.checkNotLockedOut`
    /// only looks at profiles with a PIN on this TV, so a household profile's count is read directly.
    private static func checkNotLockedOut(_ user: UserState) throws {
        if let remaining = StarkfinPinLimit.remainingWait(ownerID: user.id) {
            throw ErrorMessage(PinLockout.lockedOutMessage(username: user.username, remaining: remaining))
        }
    }
}
