//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// The "subtitle mode set in Starkfin" marker (track selection spec, rule 3). Choosing a subtitle mode in Starkfin's
/// settings sets it. It lives in the user's Jellyfin display preferences under Starkfin's own client name, so it is
/// per user, not per device: a choice made on the iPhone also counts on the Apple TV. Choosing the mode in Jellyfin's
/// web app doesn't set it.
public enum SubtitleModeMarker {

    /// `/DisplayPreferences/{id}`: any string; the server hashes a non-GUID id.
    public static let displayPreferencesID = "starkfin"
    /// One client name for every Starkfin device (the sign-in's client is "Starkfin tvOS", "Starkfin iOS" and so on).
    public static let client = "Starkfin"
    public static let key = "subtitleModeSetInStarkfin"

    public static func isSet(in customPrefs: [String: String]) -> Bool {
        customPrefs[key] == "true"
    }

    /// `customPrefs` with the marker set; every other entry is kept, since the server replaces them all on a save.
    public static func marking(_ customPrefs: [String: String]) -> [String: String] {
        var customPrefs = customPrefs
        customPrefs[key] = "true"
        return customPrefs
    }

    /// The device's copy after reading the server: a save that failed and is still owed keeps it set.
    public static func cachedValue(afterReading customPrefs: [String: String], savePending: Bool) -> Bool {
        savePending || isSet(in: customPrefs)
    }

    /// `CustomPrefs` from a `GET /DisplayPreferences/{id}` body, string values only. The server writes `null` for
    /// entries this client never set ("tvhome", "dashboardTheme"), which the SDK's `[String: String]` can't decode.
    public static func customPrefs(fromDisplayPreferencesJSON data: Data) -> [String: String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let customPrefs = object["CustomPrefs"] as? [String: Any]
        else { return [:] }

        return customPrefs.compactMapValues { $0 as? String }
    }
}
