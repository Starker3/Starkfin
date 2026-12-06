//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// What the app stores as the signed-in profile (`Defaults[.lastSignedInUserID]`) after a sign-in fails because the
/// chosen profile's stored record has gone (NER-1022).
///
/// Upstream stores the chosen profile before it looks the record up, then "signed out" when the record is missing.
/// When another profile was open, it stays open, so the stored value would no longer name it. A sign-in expiry check
/// that compares the two would then ignore a real expiry on the open profile, and upstream's per-profile settings
/// would be read from the signed-out suite.
public enum FailedSignInRules {

    /// The profile to store as signed in: the one still open, or `nil` (signed out) when none is.
    public static func signedInUserID(afterFailureWithOpenProfile openUserID: String?) -> String? {
        openUserID
    }
}
