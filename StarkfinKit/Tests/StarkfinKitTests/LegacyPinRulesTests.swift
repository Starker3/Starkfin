//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct LegacyPinRulesTests {

    // MARK: - Which PINs

    @Test
    func `a 6-digit PIN from before 15 Nov is a leftover (NER-1041)`() {
        #expect(LegacyPinRules.isLegacy("123456"))
    }

    @Test
    func `any other length from an older build is a leftover too`() {
        #expect(LegacyPinRules.isLegacy("12345"))
        #expect(LegacyPinRules.isLegacy("12345678"))
    }

    @Test
    func `a 4-digit PIN, or none, isn't`() {
        #expect(!LegacyPinRules.isLegacy("1234"))
        #expect(!LegacyPinRules.isLegacy(""))
        #expect(!LegacyPinRules.isLegacy(nil))
    }

    // MARK: - The notice after it's used

    @Test
    func `a profile that can change its own PIN is told where`() {
        let notice = LegacyPinRules.usedNotice(.own(canChange: true))

        #expect(notice == "Your PIN is from before every PIN was 4 digits. Change it to a 4-digit PIN in Settings.")
    }

    @Test
    func `a Restricted profile is told a Full profile changes it`() {
        let notice = LegacyPinRules.usedNotice(.own(canChange: false))

        #expect(notice ==
            "Your PIN is from before every PIN was 4 digits. A Full profile can change it to 4 digits in Settings > Profiles.")
    }

    @Test
    func `a Full profile's PIN used by someone else, to unlock or approve, is named`() {
        let notice = LegacyPinRules.usedNotice(.fullProfile(name: "Sam"))

        #expect(notice == "Sam's PIN is from before every PIN was 4 digits. Sam can change it to 4 digits in Settings.")
    }

    @Test
    func `a PIN that can't be tied to one Full profile names nobody`() {
        let notice = LegacyPinRules.usedNotice(.unnamed)

        #expect(notice == "This PIN is from before every PIN was 4 digits. Change it to a 4-digit PIN in Settings.")
    }

    @Test
    func `the unlock toast names a Full profile only when exactly one has that PIN`() {
        #expect(LegacyPinRules.unlockOwner(isLockPin: true, fullProfilesWithPin: ["Sam"]) == .lockPin)
        #expect(LegacyPinRules.unlockOwner(isLockPin: false, fullProfilesWithPin: ["Sam"]) == .fullProfile(name: "Sam"))
        // Two Full profiles share it: naming one would be a guess.
        #expect(LegacyPinRules.unlockOwner(isLockPin: false, fullProfilesWithPin: ["Sam", "Alex"]) == .unnamed)
        #expect(LegacyPinRules.unlockOwner(isLockPin: false, fullProfilesWithPin: []) == nil)
    }

    @Test
    func `the Lock PIN says where it's changed`() {
        let notice = LegacyPinRules.usedNotice(.lockPin)

        #expect(notice == "The Lock PIN is from before every PIN was 4 digits. Change it to a 4-digit PIN in Settings > Profiles.")
    }

    @Test
    func `no notice ever gives the PIN's length`() {
        let owners: [LegacyPinOwner] = [
            .own(canChange: true), .own(canChange: false), .profile(name: "Sam"), .fullProfile(name: "Sam"), .lockPin,
        ]

        for owner in owners {
            #expect(!LegacyPinRules.usedNotice(owner).contains("6"))
            #expect(!LegacyPinRules.rowWarning(owner).contains("6"))
        }
    }

    // MARK: - Its row in Settings

    @Test
    func `a PIN row says to change a leftover PIN, until it is`() {
        #expect(LegacyPinRules.rowValue(isOn: true, isLegacy: true) == "Change to 4 digits")
        #expect(LegacyPinRules.rowValue(isOn: true, isLegacy: false) == "On")
        #expect(LegacyPinRules.rowValue(isOn: false, isLegacy: false) == "Off")
    }

    @Test
    func `a PIN that's off has nothing to change, whatever is stored`() {
        #expect(LegacyPinRules.rowValue(isOn: false, isLegacy: true) == "Off")
    }

    @Test
    func `the row's warning follows who can change it`() {
        #expect(LegacyPinRules
            .rowWarning(.own(canChange: true)) == "Your PIN is from before every PIN was 4 digits. Change it to a 4-digit PIN.")
        #expect(LegacyPinRules
            .rowWarning(.own(canChange: false)) ==
            "Your PIN is from before every PIN was 4 digits. A Full profile can change it to 4 digits in Settings > Profiles.")
        #expect(LegacyPinRules
            .rowWarning(.profile(name: "Sam")) == "Sam's PIN is from before every PIN was 4 digits. Change it to a 4-digit PIN.")
        #expect(LegacyPinRules
            .rowWarning(.fullProfile(name: "Sam")) ==
            "Sam's PIN is from before every PIN was 4 digits. Sam can change it to 4 digits in Settings.")
        #expect(LegacyPinRules.rowWarning(.lockPin) == "The Lock PIN is from before every PIN was 4 digits. Change it to a 4-digit PIN.")
    }
}
