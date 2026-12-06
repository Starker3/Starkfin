//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct DeviceWordingTests {

    @Test
    func `this Apple TV and this TV name the device`() {
        #expect(DeviceWording.adapt("Sign out of Mia on this Apple TV?", device: "iPhone") == "Sign out of Mia on this iPhone?")
        #expect(DeviceWording.adapt("Enter your PIN to lock this TV to Mia", device: "iPad") == "Enter your PIN to lock this iPad to Mia")
    }

    @Test
    func `StarkfinKit's own sentences change too`() {
        #expect(
            DeviceWording.adapt(HouseholdCopy.openQuestionTitle, device: "iPhone")
                == "Require household PIN to open this account on this iPhone?"
        )
        #expect(DeviceWording.adapt(ProfileTypeRules.firstProfileMessage(hasPin: false), device: "iPhone")
            .contains("first profile on this iPhone"))
    }

    @Test
    func `text that doesn't name the TV is unchanged`() {
        #expect(DeviceWording.adapt("Enter Mia's PIN", device: "iPhone") == "Enter Mia's PIN")
        #expect(DeviceWording.adapt("TV shows", device: "iPhone") == "TV shows")
    }

    @Test
    func `on the Apple TV nothing changes`() {
        let text = "Sign out of Mia on this Apple TV?"
        #expect(DeviceWording.adapt(text, device: "Apple TV") == text)
    }

    @Test
    func `only whole phrases change`() {
        #expect(DeviceWording.adapt("Hide this TV show", device: "iPhone") == "Hide this TV show")
        #expect(DeviceWording.adapt("Sign out of this TV.", device: "iPhone") == "Sign out of this iPhone.")
        #expect(DeviceWording.adapt("Lock this TV", device: "iPad") == "Lock this iPad")
    }

    @Test
    func `a locked TV names the device`() {
        #expect(DeviceWording.adapt("unlocking a locked TV.", device: "iPhone") == "unlocking a locked iPhone.")
        #expect(DeviceWording.adapt("unlocking a locked Apple TV.", device: "iPad") == "unlocking a locked iPad.")
        #expect(DeviceWording.adapt("a locked TV show", device: "iPhone") == "a locked TV show")
        #expect(DeviceWording.adapt("a locked TVs", device: "iPhone") == "a locked TVs")
    }

    @Test
    func `the household PIN explanation names the device`() {
        #expect(
            DeviceWording.adapt(HouseholdCopy.householdPinExplanation, device: "iPhone")
                == "Approves changes to profiles, like adding a profile, age limits or unlocking a locked iPhone."
        )
        #expect(
            DeviceWording.adapt(HouseholdCopy.householdPinExplanation, device: "iPad")
                == "Approves changes to profiles, like adding a profile, age limits or unlocking a locked iPad."
        )
    }

    @Test
    func `the open switch's later hint still names Settings and Security`() {
        // The iOS copy StarkfinHouseholdOpenPin replaces this phrase with Settings > Household PIN (Task 4, S10).
        // A wording change here must update that copy too.
        #expect(HouseholdCopy.openSwitchLater.contains("Settings > Security"))
    }
}
