//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What the open profile's avatar shows outside Who's Watching (NER-992: iOS's profile button and Settings).
public enum OpenProfileAvatarSource: Equatable, Sendable {

    /// The built-in avatar chosen for the profile on this device.
    case builtIn(BuiltInAvatar)
    /// A household profile's initial, as its Who's Watching tile draws it.
    case initial(String)
    /// A household profile's picture in Homestead, as its Who's Watching tile draws it (NER-1082), with its initial
    /// until it loads.
    case householdPicture(URL, initial: String)
    /// The profile's Jellyfin picture, with its own placeholder.
    case picture
}

/// The open profile's avatar matches its Who's Watching tile, so it's the simplest way to see which profile is open
/// (owner, 26 Nov).
public enum OpenProfileAvatarRules {

    /// - Parameters:
    ///   - builtInAvatarID: The stored choice (`BuiltInAvatar.id`), empty for none.
    ///   - householdName: A household profile's name from its household record; `nil` for any other profile.
    ///   - householdPicture: A household profile's picture in Homestead (`HouseholdAvatarRules.pictureURL`).
    public static func source(builtInAvatarID: String, householdName: String?, householdPicture: URL? = nil) -> OpenProfileAvatarSource {
        if let builtIn = BuiltInAvatar.stored(builtInAvatarID) {
            return .builtIn(builtIn)
        }

        if let initial = householdName?.first.map({ String($0).uppercased() }) {
            if let householdPicture {
                return .householdPicture(householdPicture, initial: initial)
            }
            return .initial(initial)
        }

        return .picture
    }
}
