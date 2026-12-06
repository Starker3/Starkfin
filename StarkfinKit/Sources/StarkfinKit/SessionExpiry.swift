//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// When an HTTP 401 signs the profile out and returns to Who's Watching (spec 6).
public enum SessionExpiryRules {

    /// A 401 on a profile's client signs out only that profile, and only while the app is on it and staying on it.
    ///
    /// - Parameters:
    ///   - clientUserID: the profile whose client got the 401.
    ///   - currentUserID: the profile signed in now, `nil` when nobody is.
    ///   - signedInUserID: the profile the app is on or switching to (`Defaults[.lastSignedInUserID]`), set before a
    ///     switch starts and cleared before a sign-out. `nil` when signing out.
    ///
    /// A late 401 from a previous profile's client is ignored. So is one that lands while the app is switching away
    /// from its profile, before the next profile is current (NER-978): it would otherwise sign out the profile being
    /// switched to, as soon as the switch finished.
    public static func signsOut(clientUserID: String, currentUserID: String?, signedInUserID: String?) -> Bool {
        clientUserID == currentUserID && clientUserID == signedInUserID
    }
}
