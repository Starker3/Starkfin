//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Homestead's answers are checked before the app acts on them (NER-1015). No family member can make Homestead send a
/// wrong id, but the plugin is young; a faulty answer mustn't overwrite another stored profile's sign-in, store a
/// Full type under someone else's id, or delete profiles from the device.
public extension HouseholdCopy {

    /// `/switch` gave a sign-in for another user than the tile's (NER-1015).
    static let openedAnotherProfile = "The server answered for a different profile, so this one wasn't opened. Try again."

    /// `/create` gave the id of an account already on this device (NER-1015).
    static let createdIDInUse = "The server gave the new profile an account that's already on this device, so it wasn't set up here."
}

public extension HouseholdRules {

    /// After `/switch`, the sign-in it gave belongs to the tile's profile (`signedInUserID`: `/Users/Me` for that
    /// sign-in). Anything else is refused, so it's never saved over another profile.
    static func openedProfileMatches(tileProfileID: String, signedInUserID: String) -> Bool {
        sameID(tileProfileID, signedInUserID)
    }

    /// After `/create`, the id it gave isn't a stored account that isn't a household profile (the main, or any
    /// ordinary profile): a type written under it could make that account Full.
    static func acceptsCreatedProfileID(_ id: String, stored: [StoredProfile]) -> Bool {
        !stored.contains { $0.householdMainID == nil && sameID($0.id, id) }
    }

    /// A stored household profile missing from a fresh list stays on the device, hidden from Who's Watching, until
    /// the server confirms it's gone: its own sign-in is refused (401), as it is once Homestead deletes the user.
    /// `ownSignInStatus` is `/Users/Me` with the profile's sign-in; `nil` for no answer or no sign-in here.
    static func removesMissingProfile(ownSignInStatus: Int?) -> Bool {
        ownSignInStatus == 401
    }
}
