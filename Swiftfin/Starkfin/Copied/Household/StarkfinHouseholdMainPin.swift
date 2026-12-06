//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdMainPin.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import Logging
import StarkfinKit

extension StoredValues.Keys.User {

    /// The account's PIN on this TV was called wrong by Homestead (fix round 1, I2).
    static func starkfinPinIsOutdated(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinIsOutdated", default: false)
    }
}

extension UserState {

    /// A household main's PIN on this TV that Homestead has called wrong: the web PIN changed. It's kept as the
    /// PIN (the account still asks for one, and it still counts as a way out of the lock), but it no longer opens
    /// the account when the server gives no answer. Setting or removing the PIN here clears it.
    var starkfinPinIsOutdated: Bool {
        get {
            StoredValues[.User.starkfinPinIsOutdated(id: id)]
        }
        nonmutating set {
            StoredValues[.User.starkfinPinIsOutdated(id: id)] = newValue
        }
    }
}

/// A household main account's own PIN follows Homestead (owner, 15 Nov), so a PIN changed in Homestead's web
/// page is the PIN on this TV too (`HouseholdMainPinRules`). Wherever this TV checks that account's own PIN
/// (opening it on Who's Watching, deleting it there, "your PIN" in Settings, approving a Full profile, the
/// household's main PIN step, a play link, the old PIN before a change, the profile lock), it's asked on the
/// 4-digit number keyboard and checked with `/verify-pin` and the main account's stored sign-in:
///
/// - a match is allowed, and replaces a different PIN on this TV, quietly;
/// - a wrong PIN is a wrong PIN, counted as today;
/// - no answer falls back to the PIN on this TV, so the account still opens offline. With none, with one the
///   server has called wrong since (out of date), or with one that isn't 4 digits, it fails and nothing counts.
///
/// The main's list is refreshed while its PIN is typed, and a match is stored only while that list still says
/// the PIN is the server's (fix rounds 1 and 2). A PIN the server called wrong never unlocks the lock here.
/// The miss is counted before the server is asked (N1) and taken back when the PIN on this TV decides, which
/// then counts it itself. Neither the PIN nor Homestead's answer is ever logged.
enum StarkfinHouseholdMainPin {

    private static let logger = Logger.swiftfin()

    /// `user`'s own row when its PIN follows Homestead. `nil` for every other account: its PIN is checked on
    /// this TV as before (owner rule 1).
    static func serverMain(of user: UserState) -> HouseholdMember? {
        HouseholdMainPinRules.serverPinMain(
            record: StarkfinHouseholdStore.record(for: user.id),
            isAdministrator: user.data.policy?.isAdministrator == true,
            isHouseholdProfile: user.starkfinIsHouseholdProfile
        )
    }

    /// The PIN on this TV that may stand in for the server's when it gives no answer: `nil` with none, or when
    /// the server has called it wrong since (fix round 1, I2).
    static func storedPin(of user: UserState) -> String? {
        user.starkfinPinIsOutdated ? nil : keychainPin(of: user)
    }

    /// The PIN on this TV, out of date or not (`starkfinHasPin`).
    private static func keychainPin(of user: UserState) -> String? {
        user.starkfinHasPin ? Container.shared.keychainService().get("\(user.id)-pin") : nil
    }

    /// After the server answered `check` for `entry`: a PIN on this TV that it called wrong is out of date, and
    /// no longer opens the account offline until the next match replaces it.
    private static func noteOutdatedPin(after check: HouseholdOwnPinCheck, entry: String, of user: UserState) {
        if HouseholdMainPinRules.storedPinIsOutdated(after: check, entry: entry, storedPin: keychainPin(of: user)) {
            user.starkfinPinIsOutdated = true
        }
    }

    /// Stores a PIN the server matched, while the record still says it's the server's PIN (a PIN, no LAN
    /// bypass, fix round 1, I3). It clears the count, an old hint and the out-of-date mark. Otherwise only the
    /// count is cleared.
    private static func storeMatchedPin(_ pin: String, of user: UserState) {
        // The server has matched it, so it's no longer a sign-in-screen PIN to drop (fix round 1, I3).
        user.starkfinPinChosenAtSignIn = false

        if serverMain(of: user) != nil, storedPin(of: user) != pin {
            StarkfinProfileStore.setPin(pin, of: user)
        } else {
            StarkfinPinLimit.reset(user)
        }
    }

    // MARK: - Checking

    /// Asks for `user`'s PIN when it follows Homestead and checks it there. Returns the PIN, or `nil` for an
    /// account whose PIN is checked on this TV as before, which the caller then checks. Throws the message for a
    /// wrong PIN, a wait or a check that couldn't be made, or `CancellationError` on Cancel.
    ///
    /// A household main's list is refreshed, as for a household profile's own PIN (fix round 1, I3): a PIN
    /// added on the web, or LAN bypass turned on, may be days newer than the cache. The list timeout is short,
    /// and no answer keeps the cache. When the cache says there's a server PIN, the keyboard shows straight
    /// away and the refresh runs while the PIN is typed; it's waited for only before the server check (fix
    /// round 2, N3). When the cache says there's none, nothing would be asked, so the refresh is waited for
    /// first.
    @MainActor
    static func confirmIfFollowsServer(
        _ user: UserState,
        reason: String?,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> String? {
        try await confirm(user, reason: reason, authenticationAction: authenticationAction)?.pin
    }

    /// `confirmIfFollowsServer`, saying where the PIN was checked: Homestead's match, or this TV's copy (no
    /// answer, or the main no longer follows the server). Changing the household PIN asks for the current one
    /// again only when it wasn't Homestead's match (owner, 15 Nov).
    @MainActor
    static func confirmMainPin(
        _ user: UserState,
        reason: String?,
        authenticationAction: LocalUserAuthenticationAction?,
        accessToken: String? = nil
    ) async throws -> ConfirmedMainPin? {
        try await confirm(user, reason: reason, authenticationAction: authenticationAction, accessToken: accessToken)?.source
    }

    /// `accessToken`: a sign-in to ask Homestead with instead of the stored one, kept in memory only: a household
    /// main back through Quick Connect is checked with its new sign-in before that's stored (NER-1014).
    @MainActor
    private static func confirm(
        _ user: UserState,
        reason: String?,
        authenticationAction: LocalUserAuthenticationAction?,
        accessToken: String? = nil
    ) async throws -> (pin: String, source: ConfirmedMainPin)? {
        guard HouseholdMainPinRules.isHouseholdMain(
            record: StarkfinHouseholdStore.record(for: user.id),
            isAdministrator: user.data.policy?.isAdministrator == true,
            isHouseholdProfile: user.starkfinIsHouseholdProfile
        ) else { return nil }
        guard serverMain(of: user) != nil else {
            await StarkfinHouseholdStore.refresh(accountID: user.id, accessToken: accessToken)

            guard serverMain(of: user) != nil else { return nil }

            return try await askAndCheck(
                user,
                reason: reason,
                authenticationAction: authenticationAction,
                pendingRefresh: nil,
                accessToken: accessToken
            )
        }

        let refresh = Task { @MainActor in
            _ = await StarkfinHouseholdStore.refresh(accountID: user.id, accessToken: accessToken)
        }
        return try await askAndCheck(
            user,
            reason: reason,
            authenticationAction: authenticationAction,
            pendingRefresh: refresh,
            accessToken: accessToken
        )
    }

    /// The 4-digit keyboard, then the check. Once `pendingRefresh` has answered, its record decides: a main that
    /// no longer follows the server (its PIN removed on the web, LAN bypass, a refused sign-in, no longer a
    /// household) gets today's check of the PIN on this TV, or none without one.
    @MainActor
    private static func askAndCheck(
        _ user: UserState,
        reason: String?,
        authenticationAction: LocalUserAuthenticationAction?,
        pendingRefresh: Task<Void, Never>?,
        accessToken: String? = nil
    ) async throws -> (pin: String, source: ConfirmedMainPin) {
        // A Settings prompt during the account's grace is skipped, with what was confirmed then (owner, 16 Nov).
        if let kept = StarkfinPinGrace.reuse(for: user), let pin = kept.pin {
            return (pin, kept)
        }

        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        try checkNotLockedOut(user)

        let promptKind = StarkfinPinGrace.kind
        // A household main's PIN is called the household PIN wherever it's asked for (owner, 15 Nov).
        let pin = try await authenticationAction.starkfinServerPin(
            reason: HouseholdCopy.namingHouseholdPin(reason ?? HouseholdCopy.pinPrompt(name: user.username, household: true))
        )

        await pendingRefresh?.value

        guard let main = serverMain(of: user) else {
            if user.starkfinHasPin {
                try StarkfinPinLimit.verify(pin, storedPin: keychainPin(of: user), for: user)
                StarkfinPinGrace.confirmed(.thisTV(pin), for: user, askedAs: promptKind)
                return (pin, .thisTV(pin))
            }
            return (pin, .notAsked)
        }

        let confirmed = try await verify(pin, for: user, main: main, accessToken: accessToken)
        StarkfinPinGrace.confirmed(confirmed, for: user, askedAs: promptKind)
        return (pin, confirmed)
    }

    /// Checks `pin` on Homestead for `user`, whose row is `main`, per the rules above, and says where it was
    /// confirmed.
    @MainActor
    @discardableResult
    static func verify(
        _ pin: String,
        for user: UserState,
        main: HouseholdMember,
        accessToken: String? = nil
    ) async throws -> ConfirmedMainPin {
        // A wait that started while the prompt was open still applies.
        try checkNotLockedOut(user)

        var miss: StarkfinPinLimit.RecordedMiss?
        let check: HouseholdOwnPinCheck

        // `accessToken`: a sign-in not stored yet (NER-1014); otherwise the stored one.
        if let server = StarkfinHouseholdStore.server(for: user),
           let client = accessToken.map({ HomesteadClient(server: server, accessToken: $0) }) ?? HomesteadClient(
               account: user,
               server: server
           )
        {
            // Counted before the server is asked: counted after, a force-quit during the wait would try PINs
            // without limit (N1).
            miss = StarkfinPinLimit.recordMiss(ownerID: user.id)
            check = try await self.check(pin, profileID: main.id, client: client)
        } else {
            // The sign-in isn't on this TV: the server can't be asked.
            check = .refused
        }

        noteOutdatedPin(after: check, entry: pin, of: user)
        let storedPin = storedPin(of: user)

        let outcome = HouseholdMainPinRules.outcome(of: check, entry: pin, storedPin: storedPin)

        // Only a wrong PIN keeps the count made before asking (NER-977). Homestead's limit takes it back with any
        // wait it started, so the right PIN entered while that limit is on doesn't make this TV's wait grow.
        if !HouseholdMainPinRules.keepsCountedMiss(outcome) {
            miss.map(StarkfinPinLimit.takeBack)
        }

        switch outcome {
        case .allow:
            storeMatchedPin(pin, of: user)
            return .server(pin)

        case .wrong:
            if let wait = miss?.wait {
                throw ErrorMessage(PinLockout.lockedOutMessage(username: user.username, remaining: wait))
            }
            throw ErrorMessage(HouseholdCopy.wrongMainPin(main: user.username))

        case .tooMany:
            // Homestead's wait, not this TV's: it never shows or extends this TV's wait (NER-977).
            throw ErrorMessage(HouseholdCopy.tooManyPins)

        case .checkStoredPin:
            // Today's check, which counts a wrong PIN itself, so the count made before asking was taken back.
            if check == .refused {
                await StarkfinHouseholdStore.refresh(accountID: user.id, accessToken: accessToken)
            }
            try StarkfinPinLimit.verify(pin, storedPin: storedPin, for: user)
            return .thisTV(pin)

        case .unchecked:
            // No PIN here that could stand in: nothing to count (taken back above), and the check fails.
            if check == .refused {
                await StarkfinHouseholdStore.refresh(accountID: user.id, accessToken: accessToken)
            }
            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
        }
    }

    /// `/verify-pin` for `profileID`, as an own-PIN check. Throws only `CancellationError`, which keeps the
    /// count made before asking, as a force-quit does.
    @MainActor
    static func check(_ pin: String, profileID: String, client: HomesteadClient) async throws -> HouseholdOwnPinCheck {
        let status: Int?
        do {
            // Shorter than other calls: the PIN on this TV takes over with no answer (fix round 1, M7).
            try await client.verifyPin(profileID: profileID, pin: pin, timeout: HomesteadClient.mainPinTimeout)
            status = 200
        } catch {
            guard !starkfinIsCancellation(error) else { throw CancellationError() }

            status = HomesteadClient.status(of: error)
        }

        let check = HouseholdLockRules.ownPinCheck(status: status)
        if check != .match {
            // Only the status: a refusal's body is Homestead's and stays out of the log.
            logger.info(
                "A household main account's PIN wasn't confirmed by the server",
                metadata: ["status": .string(status.map(String.init) ?? "no answer")]
            )
        }
        return check
    }

    /// The wait message while `user` is waiting out the wrong-PIN limit. Read directly, since
    /// `StarkfinPinLimit.checkNotLockedOut` only looks at profiles with a PIN on this TV.
    static func checkNotLockedOut(_ user: UserState) throws {
        if let remaining = StarkfinPinLimit.remainingWait(ownerID: user.id) {
            throw ErrorMessage(PinLockout.lockedOutMessage(username: user.username, remaining: remaining))
        }
    }

    // MARK: - A PIN removed on the web

    /// After a household refresh: a main whose PIN was removed in Homestead loses its PIN on this TV too.
    /// `previous` is the record before the refresh. Its PIN going is a Full profile's way out going, so PIN to
    /// leave turns off, with the notice (as when it's removed in Settings).
    static func followRemovedPin(accountID: String, previous: HouseholdRecord?) {
        guard let user = StarkfinProfileStore.users.first(where: { $0.id == accountID }),
              HouseholdMainPinRules.removesStoredPin(
                  previous: previous,
                  record: StarkfinHouseholdStore.record(for: user.id),
                  isAdministrator: user.data.policy?.isAdministrator == true,
                  isHouseholdProfile: user.starkfinIsHouseholdProfile,
                  hasStoredPin: user.starkfinHasPin
              )
        else { return }

        let before = user.starkfinProfileSummary

        StarkfinProfileStore.resetPin(of: user)
        StarkfinProfileLockStore.pinRemoved(.profilePin(before))
        logger.info("A household main account's PIN was removed on the server, so it's removed here too")
    }

    // MARK: - The profile lock

    /// The household mains whose PIN the unlock prompt checks on Homestead: Full on this TV, PIN on the server.
    static func lockMains() -> [UserState] {
        StarkfinHouseholdStore.accounts().filter { user in
            user.starkfinProfileType == .full && serverMain(of: user) != nil
        }
    }

    /// What the unlock prompt's server check for household mains found.
    struct LockCheck {

        /// The main whose server PIN this is. Its PIN on this TV now follows it.
        var match: UserState?
        /// Mains whose own check got no answer or a refusal: their PIN on this TV may stand in.
        var unchecked: [UserState] = []
        /// Each main's answer, in the own-PIN check's terms, for the take-back rule.
        var answers: [HouseholdOwnPinCheck] = []
        /// The same answers by main id, for which mains' PINs on this TV were tried
        /// (`HouseholdLockRules.triedFallbackPins`, NER-977).
        var answersByMain: [String: HouseholdOwnPinCheck] = [:]
    }

    /// The unlock prompt's server check for `mains`. `silentServers` collects servers that didn't answer, so
    /// the household check doesn't wait on them again. A main that can't be asked with its sign-in counts as a
    /// refusal. Throws only `CancellationError`.
    @MainActor
    static func checkForLock(_ pin: String, mains: [UserState], silentServers: inout Set<String>) async throws -> LockCheck {
        var result = LockCheck()

        for user in mains {
            guard let main = serverMain(of: user), let server = StarkfinHouseholdStore.server(for: user) else {
                result.unchecked.append(user)
                result.answers.append(.refused)
                result.answersByMain[user.id] = .refused
                continue
            }
            guard !silentServers.contains(server.id) else {
                result.unchecked.append(user)
                result.answers.append(.unreachable)
                result.answersByMain[user.id] = .unreachable
                continue
            }
            guard let client = HomesteadClient(account: user, server: server) else {
                result.unchecked.append(user)
                result.answers.append(.refused)
                result.answersByMain[user.id] = .refused
                continue
            }

            let check = try await check(pin, profileID: main.id, client: client)
            result.answers.append(check)
            result.answersByMain[user.id] = check
            noteOutdatedPin(after: check, entry: pin, of: user)

            switch check {
            case .match:
                storeMatchedPin(pin, of: user)
                result.match = user
                return result

            case .wrong, .tooMany:
                // The unlock prompt counts from `answers`: a 429 is taken back unless something else keeps it
                // (NER-977, `HouseholdLockRules.takesBackUncheckedMiss`).
                continue

            case .refused:
                result.unchecked.append(user)
                await StarkfinHouseholdStore.refresh(accountID: user.id)

            case .unreachable:
                result.unchecked.append(user)
                silentServers.insert(server.id)
            }
        }

        return result
    }
}
