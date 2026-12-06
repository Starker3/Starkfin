//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// The PIN step when an account already on the device signs in again (`UserSignInViewModel.saveExisting`).
public enum SignInAgainPinCheck: Equatable, Sendable {

    /// No PIN: the password was the proof.
    case none
    /// The household PIN, checked on Homestead with the new sign-in.
    case householdServer
    /// The account's PIN on this device, as before.
    case thisDevice
}

/// Owner, 26 Nov (NER-1014): a household main signing in again used to have its PIN checked only against the copy
/// on the device, which may be from before the household PIN changed elsewhere, so the new PIN was called wrong.
/// - With the password: no PIN. The password is the stronger proof, and the old copy isn't trusted again.
/// - Through Quick Connect: the household PIN, checked on Homestead with the new sign-in, as everywhere else
///   (NER-1043), never only against the device's copy.
public enum SignInAgainRules {

    public static func pinCheck(isHouseholdMain: Bool, withPassword: Bool) -> SignInAgainPinCheck {
        guard isHouseholdMain else { return .thisDevice }

        return withPassword ? .none : .householdServer
    }

    /// Whether the household check's answer lets the sign-in through. `followsServer`: after the refresh made with
    /// the new sign-in, the account's PIN is still on Homestead. While it is, the copy on this device alone (no
    /// answer from the server) isn't enough.
    public static func accepts(_ confirmed: ConfirmedMainPin, followsServer: Bool) -> Bool {
        switch confirmed {
        case .server, .notAsked:
            true
        case .thisTV:
            !followsServer
        }
    }

    /// The out-of-date mark on the device's PIN copy is cleared only after that copy was itself checked.
    public static func clearsOutdatedPinMark(after check: SignInAgainPinCheck) -> Bool {
        check == .thisDevice
    }
}
