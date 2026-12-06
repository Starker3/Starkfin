//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What the Apple TV says when a play link's item can't be fetched for the link's profile (NER-946), instead of
/// opening the item page, which showed "Response status code was unacceptable: 404."
public enum PlayLinkNotice {

    /// - Parameters:
    ///   - statusCode: The HTTP status Jellyfin answered the item fetch with, if it answered.
    ///   - profileName: The signed-in profile's name.
    /// - Returns: The plain message when Jellyfin answered 404 (the item is hidden from the profile by its parental
    ///   controls, or isn't on the server), or `nil` to keep the item page fallback for any other failure.
    public static func unavailable(statusCode: Int?, profileName: String) -> String? {
        guard statusCode == 404 else { return nil }

        return "This isn't available for \(profileName)."
    }
}
