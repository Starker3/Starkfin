//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct HouseholdServerChecksTests {

    private let profileID = "0f1e2d3c4b5a69788796a5b4c3d2e1f0"
    private let mainID = "aaaabbbbccccddddeeeeffff00001111"

    // MARK: - Opening (NER-1015)

    @Test
    func `the sign-in /switch gave must be the tile's profile`() {
        #expect(HouseholdRules.openedProfileMatches(tileProfileID: profileID, signedInUserID: profileID))
        // Homestead writes ids with or without dashes.
        #expect(HouseholdRules.openedProfileMatches(
            tileProfileID: "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0",
            signedInUserID: profileID
        ))
    }

    @Test
    func `a sign-in for another user, such as the main, is refused`() {
        #expect(!HouseholdRules.openedProfileMatches(tileProfileID: profileID, signedInUserID: mainID))
    }

    // MARK: - Creating

    @Test
    func `a new profile's id is accepted when it's new to this device or already a household profile`() {
        let stored = [StoredProfile(id: mainID, householdMainID: nil), StoredProfile(id: profileID, householdMainID: mainID)]

        #expect(HouseholdRules.acceptsCreatedProfileID("11112222333344445555666677778888", stored: stored))
        #expect(HouseholdRules.acceptsCreatedProfileID(profileID, stored: stored))
    }

    @Test
    func `a new profile's id that is a stored account, such as the main, is refused`() {
        let stored = [StoredProfile(id: mainID, householdMainID: nil)]

        #expect(!HouseholdRules.acceptsCreatedProfileID(mainID, stored: stored))
        #expect(!HouseholdRules.acceptsCreatedProfileID("aaaabbbb-cccc-dddd-eeee-ffff00001111", stored: stored))
    }

    // MARK: - A profile missing from the list

    @Test
    func `a missing profile is removed only once its own sign-in is refused`() {
        // The server deleted the user, so its sign-in no longer works.
        #expect(HouseholdRules.removesMissingProfile(ownSignInStatus: 401))
    }

    @Test
    func `a missing profile whose sign-in still works stays, hidden, as the list may be wrong`() {
        #expect(!HouseholdRules.removesMissingProfile(ownSignInStatus: 200))
    }

    @Test
    func `no answer, another refusal or no sign-in here keeps it, hidden`() {
        #expect(!HouseholdRules.removesMissingProfile(ownSignInStatus: nil))
        #expect(!HouseholdRules.removesMissingProfile(ownSignInStatus: 500))
        #expect(!HouseholdRules.removesMissingProfile(ownSignInStatus: 403))
    }
}
