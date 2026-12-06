//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// How a household main account's own PIN check ends (owner, 15 Nov).
public enum HouseholdMainPinOutcome: Equatable, Sendable {

    /// The server took it. `storesPin`: this TV's PIN differs, or it has none, so this PIN replaces it.
    case allow(storesPin: Bool)
    /// A wrong PIN, counted as today.
    case wrong
    /// Homestead's own limit. Not counted as a wrong PIN (NER-977, `keepsCountedMiss`).
    case tooMany
    /// The server couldn't check it: the PIN on this TV decides, as before.
    case checkStoredPin
    /// The server couldn't check it and this TV has no PIN to go by: the check fails (fails closed).
    case unchecked
}

/// A household main account's own PIN follows Homestead (owner, 15 Nov): wherever this TV checks it, it's
/// checked with `/verify-pin` and the main account's stored sign-in, and the PIN on this TV follows the
/// server's. With no answer, the PIN on this TV decides, so the account still opens offline. Without
/// Homestead, or for any other account, nothing changes (owner rule 1).
public enum HouseholdMainPinRules {

    /// The account's own row when its PIN is checked on the server: a household main (Homestead there, a main
    /// row with profiles, the sign-in not refused), not an administrator (D15) and not a household profile, as
    /// for the main PIN sync (P5). Its PIN must be on Homestead and not skipped on the local network, where
    /// `/verify-pin` takes any digits that must never become the PIN on this TV. `nil`: checked on this TV.
    public static func serverPinMain(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> HouseholdMember? {
        guard let main = householdMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile),
              main.hasPin,
              !main.bypassPinOnLocalNetwork
        else { return nil }

        return main
    }

    /// What `/verify-pin`'s answer means for a main's own PIN. `storedPin` is the PIN on this TV that may
    /// stand in for the server's: `nil` with none, or one known to be out of date (`storedPinIsOutdated`).
    /// A refusal (the main's sign-in or row gone) can't check it either, so it's treated as no answer. A PIN
    /// here that isn't 4 digits can't be the server's and can't match the 4-digit entry, so with no answer
    /// it's unchecked and nothing is counted (fix round 1, M5).
    public static func outcome(of check: HouseholdOwnPinCheck, entry: String, storedPin: String?) -> HouseholdMainPinOutcome {
        switch check {
        case .match:
            .allow(storesPin: storedPin != entry)
        case .wrong:
            .wrong
        case .tooMany:
            .tooMany
        case .refused, .unreachable:
            storedPin.map(HouseholdPinRules.isValid) == true ? .checkStoredPin : .unchecked
        }
    }

    /// Whether the wrong PIN counted before `/verify-pin` was asked (N1) stays counted after `outcome`. Only a
    /// wrong PIN keeps it (NER-977):
    /// - Homestead's own limit (429) said nothing about the PIN, and it's what stops guessing while it's on.
    ///   Counted too, the right PIN entered after this TV's wait would start a longer one (2, then 10 minutes).
    /// - With no answer, the PIN on this TV counts for itself (`checkStoredPin`), or nothing was checked.
    /// - A match clears the count anyway.
    public static func keepsCountedMiss(_ outcome: HouseholdMainPinOutcome) -> Bool {
        outcome == .wrong
    }

    /// The server called this entry wrong, and it's the PIN on this TV: the web PIN has changed, so this copy
    /// must no longer open the account when there's no answer (fix round 1, I2). It stays out of use until the
    /// next match replaces it.
    public static func storedPinIsOutdated(after check: HouseholdOwnPinCheck, entry: String, storedPin: String?) -> Bool {
        check == .wrong && storedPin == entry
    }

    /// After a household refresh: the main had a PIN on Homestead (`previous`) and no longer has one, but this
    /// TV still has one, so it's removed here too. Only that change counts: a PIN the server never had (a
    /// leftover 6-digit PIN, or a sync that failed) was never removed there, and is kept. A PIN that's only
    /// skipped on the local network (`RequiresPin` false, `HasPin` true) still exists and is kept.
    public static func removesStoredPin(
        previous: HouseholdRecord?,
        record: HouseholdRecord?,
        isAdministrator: Bool,
        isHouseholdProfile: Bool,
        hasStoredPin: Bool
    ) -> Bool {
        guard hasStoredPin,
              previous?.main?.hasPin == true,
              let main = householdMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile)
        else { return false }

        return !main.requiresPin && !main.hasPin
    }

    /// In the profile lock's unlock prompt, a household main's PIN on this TV that the server can take (4
    /// digits) is checked on the server first, with this copy only when there's no answer. Any other length
    /// can't be the server's, so it stays an ordinary PIN on this TV.
    public static func isServerFirstLockPin(_ storedPin: String) -> Bool {
        HouseholdPinRules.isValid(storedPin)
    }

    /// Whether a Full profile's PIN on this TV may unlock the profile lock by itself. One the server has called
    /// wrong (out of date) never does, whatever the main's state now: a refused sign-in, LAN bypass or no
    /// longer a household (fix round 2, N1).
    public static func unlocksLocally(isOutdated: Bool) -> Bool {
        !isOutdated
    }

    /// Whether a Full profile's PIN on this TV counts as a way out of the lock. An out-of-date one counts only
    /// while the server can check the main's PIN, which then unlocks instead. Otherwise nothing could take it,
    /// so it's no way out, and a lock that depended on it ends rather than leaving the TV stuck (R3, as P3
    /// does for a server PIN that can't be checked).
    public static func countsAsWayOut(hasPin: Bool, isOutdated: Bool, followsServer: Bool) -> Bool {
        hasPin && (!isOutdated || followsServer)
    }

    /// Whether a household main has a household PIN this TV can ask for: Settings' "· PIN", its own PIN before
    /// a protected change, and (with its switch on, `HouseholdOpenPinRules`) its lock badge and opening. `nil`
    /// for any other account, whose PIN is on this TV as before (owner rule 1). For a main: a PIN on the server
    /// that isn't skipped on the local network (`serverPinMain`), or a PIN on this TV (`hasLocalPin`), which the
    /// upstream check asks for when the server doesn't. So a PIN added on the web counts before its first
    /// match, and one removed there (or skipped on the local network) doesn't unless this TV still has a copy.
    public static func asksOwnPin(
        record: HouseholdRecord?,
        isAdministrator: Bool,
        isHouseholdProfile: Bool,
        hasLocalPin: Bool
    ) -> Bool? {
        guard isHouseholdMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile) else {
            return nil
        }

        return hasLocalPin
            || serverPinMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile) != nil
    }

    /// A household main, whatever its PIN: its record is refreshed before its PIN is checked, so a PIN added on
    /// the web or LAN bypass turned on since is seen (fix round 1, I3).
    public static func isHouseholdMain(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> Bool {
        householdMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile) != nil
    }

    private static func householdMain(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> HouseholdMember? {
        guard !isAdministrator,
              !isHouseholdProfile,
              let record,
              record.isHousehold,
              !record.mainSignInRefused
        else { return nil }

        return record.main
    }
}
