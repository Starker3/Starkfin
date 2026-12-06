//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

struct OpenStraightIntoRulesTests {

    private typealias R = OpenStraightIntoRules

    private let dad = OpenStraightIntoProfile(id: "dad", type: .full)
    private let mia = OpenStraightIntoProfile(id: "mia", type: .restricted)
    private let main = OpenStraightIntoProfile(id: "11111111111111111111111111111111", type: .full)
    private let kids = OpenStraightIntoProfile(
        id: "22222222222222222222222222222222",
        type: .restricted,
        listedByHousehold: true
    )

    private var miaSetting: OpenStraightInto {
        R.setting(profileID: "mia", type: .restricted, householdMainID: nil)
    }

    private var kidsSetting: OpenStraightInto {
        R.setting(profileID: kids.id, type: .restricted, householdMainID: main.id)
    }

    // MARK: - Text

    @Test
    func `copy from the spec`() {
        #expect(
            R.noPasscodeMessage(device: "iPhone")
                == "Set a passcode on this iPhone first. It's what protects Starkfin when it opens straight into your profile."
        )
        #expect(
            R.noPasscodeMessage(device: "iPad")
                == "Set a passcode on this iPad first. It's what protects Starkfin when it opens straight into your profile."
        )
        #expect(R.title(name: "Mia") == "Open straight into Mia")
    }

    // MARK: - Turning on

    @Test
    func `turning on is refused without a device passcode`() {
        #expect(R
            .turnOn(isHouseholdProfile: false, profileHasPin: true, householdHasPin: false, deviceHasPasscode: false) == .refusedNoPasscode)
        #expect(R
            .turnOn(isHouseholdProfile: true, profileHasPin: false, householdHasPin: false, deviceHasPasscode: false) == .refusedNoPasscode)
    }

    @Test
    func `turning on asks the profile's PIN when it has one`() {
        #expect(R
            .turnOn(isHouseholdProfile: false, profileHasPin: true, householdHasPin: false, deviceHasPasscode: true) ==
            .askPins([.profilePin]))
    }

    @Test
    func `a profile without a PIN turns it on without one`() {
        #expect(R.turnOn(isHouseholdProfile: false, profileHasPin: false, householdHasPin: false, deviceHasPasscode: true) == .askPins([]))
    }

    @Test
    func `a household profile also asks the household PIN`() {
        #expect(
            R.turnOn(isHouseholdProfile: true, profileHasPin: true, householdHasPin: true, deviceHasPasscode: true)
                == .askPins([.profilePin, .householdPin])
        )
        #expect(R
            .turnOn(isHouseholdProfile: true, profileHasPin: false, householdHasPin: true, deviceHasPasscode: true) ==
            .askPins([.householdPin]))
        #expect(R.turnOn(isHouseholdProfile: true, profileHasPin: false, householdHasPin: false, deviceHasPasscode: true) == .askPins([]))
    }

    @Test
    func `an ordinary profile is never asked a household PIN`() {
        #expect(R.turnOn(isHouseholdProfile: false, profileHasPin: false, householdHasPin: true, deviceHasPasscode: true) == .askPins([]))
    }

    // MARK: - The setting

    @Test
    func `the setting survives being stored`() throws {
        for setting in [miaSetting, kidsSetting] {
            let data = try JSONEncoder().encode(setting)
            #expect(try JSONDecoder().decode(OpenStraightInto.self, from: data) == setting)
        }
        #expect(!miaSetting.isHouseholdProfile)
        #expect(kidsSetting.isHouseholdProfile)
    }

    @Test
    func `it applies to one profile`() {
        #expect(R.isOn(miaSetting, for: "mia"))
        #expect(!R.isOn(miaSetting, for: "dad"))
        #expect(!R.isOn(nil, for: "mia"))
        // Homestead's ids may come with dashes or in capitals (household ruling P20).
        #expect(R.isOn(kidsSetting, for: "22222222-2222-2222-2222-222222222222"))
    }

    // MARK: - Launch

    @Test
    func `the lock wins at launch`() {
        let lock = ProfileLock(profileID: "leo", kind: .oneOff)
        #expect(R.launch(miaSetting, lock: lock, profiles: [dad, mia], deviceHasPasscode: true) == .lockedProfile(id: "leo"))
        #expect(R.launch(nil, lock: lock, profiles: [dad, mia], deviceHasPasscode: true) == .lockedProfile(id: "leo"))
    }

    @Test
    func `with the setting off, launch shows Who's Watching`() {
        #expect(R.launch(nil, lock: nil, profiles: [dad, mia], deviceHasPasscode: true) == .whosWatching)
    }

    @Test
    func `with the setting on, launch opens the profile`() {
        #expect(R.launch(miaSetting, lock: nil, profiles: [dad, mia], deviceHasPasscode: true) == .profile(id: "mia"))
    }

    @Test
    func `a household profile resumes only while its main account is on the device`() {
        #expect(
            R.launch(kidsSetting, lock: nil, profiles: [main, kids], deviceHasPasscode: true)
                == .householdProfile(id: kids.id, mainID: main.id)
        )
        #expect(R.launch(kidsSetting, lock: nil, profiles: [kids], deviceHasPasscode: true) == .whosWatching)
    }

    // MARK: - Turning itself off

    @Test
    func `it turns itself off when the profile is gone`() {
        #expect(R.offReason(miaSetting, profiles: [dad], deviceHasPasscode: true) == .profileGone)
        #expect(R.launch(miaSetting, lock: nil, profiles: [dad], deviceHasPasscode: true) == .whosWatching)
    }

    @Test
    func `it turns itself off when the type changes`() {
        let miaNowFull = OpenStraightIntoProfile(id: "mia", type: .full)
        #expect(R.offReason(miaSetting, profiles: [miaNowFull], deviceHasPasscode: true) == .typeChanged)

        let miaUntyped = OpenStraightIntoProfile(id: "mia", type: nil)
        #expect(R.offReason(miaSetting, profiles: [miaUntyped], deviceHasPasscode: true) == .typeChanged)
    }

    @Test
    func `it turns itself off when the passcode is removed`() {
        #expect(R.offReason(miaSetting, profiles: [mia], deviceHasPasscode: false) == .passcodeRemoved)
        #expect(R.launch(miaSetting, lock: nil, profiles: [mia], deviceHasPasscode: false) == .whosWatching)
    }

    @Test
    func `it turns itself off when Homestead no longer lists the household profile`() {
        let unlisted = OpenStraightIntoProfile(id: kids.id, type: .restricted, listedByHousehold: false)
        #expect(R.offReason(kidsSetting, profiles: [main, unlisted], deviceHasPasscode: true) == .householdProfileUnlisted)

        // No list to go by keeps it on.
        let unknown = OpenStraightIntoProfile(id: kids.id, type: .restricted, listedByHousehold: nil)
        #expect(R.offReason(kidsSetting, profiles: [main, unknown], deviceHasPasscode: true) == nil)
    }

    @Test
    func `an ordinary profile never turns off for a household list`() {
        let odd = OpenStraightIntoProfile(id: "mia", type: .restricted, listedByHousehold: false)
        #expect(R.offReason(miaSetting, profiles: [odd], deviceHasPasscode: true) == nil)
    }

    @Test
    func `the reasons are checked in order: gone, type, passcode`() {
        let miaNowFull = OpenStraightIntoProfile(id: "mia", type: .full)
        #expect(R.offReason(miaSetting, profiles: [], deviceHasPasscode: false) == .profileGone)
        #expect(R.offReason(miaSetting, profiles: [miaNowFull], deviceHasPasscode: false) == .typeChanged)
    }

    // MARK: - Coming back after time away

    @Test
    func `coming back as the same profile stays`() {
        #expect(R.afterInactivity(miaSetting, lock: nil, profiles: [dad, mia], deviceHasPasscode: true, signedInProfileID: "mia") == .stay)
    }

    @Test
    func `coming back as another profile opens the setting's profile`() {
        #expect(
            R.afterInactivity(miaSetting, lock: nil, profiles: [dad, mia], deviceHasPasscode: true, signedInProfileID: "dad")
                == .open(.profile(id: "mia"))
        )
        #expect(
            R.afterInactivity(kidsSetting, lock: nil, profiles: [main, kids], deviceHasPasscode: true, signedInProfileID: main.id)
                == .open(.householdProfile(id: kids.id, mainID: main.id))
        )
        // On Who's Watching, nobody is signed in: it opens too.
        #expect(R
            .afterInactivity(miaSetting, lock: nil, profiles: [dad, mia], deviceHasPasscode: true, signedInProfileID: nil) ==
            .open(.profile(id: "mia")))
    }

    @Test
    func `coming back with the setting off, or off by itself, shows Who's Watching`() {
        #expect(R.afterInactivity(nil, lock: nil, profiles: [dad, mia], deviceHasPasscode: true, signedInProfileID: "dad") == .whosWatching)
        #expect(R
            .afterInactivity(miaSetting, lock: nil, profiles: [mia], deviceHasPasscode: false, signedInProfileID: "mia") == .whosWatching)
    }

    @Test
    func `coming back with another profile locked opens the locked profile`() {
        let lock = ProfileLock(profileID: "leo", kind: .oneOff)
        #expect(
            R.afterInactivity(miaSetting, lock: lock, profiles: [dad, mia], deviceHasPasscode: true, signedInProfileID: "dad")
                == .open(.lockedProfile(id: "leo"))
        )
        #expect(
            R.afterInactivity(miaSetting, lock: lock, profiles: [dad, mia], deviceHasPasscode: true, signedInProfileID: "leo")
                == .stay
        )
    }

    @Test
    func `coming back to a household profile whose main is gone shows Who's Watching`() {
        #expect(R
            .afterInactivity(kidsSetting, lock: nil, profiles: [kids], deviceHasPasscode: true, signedInProfileID: nil) == .whosWatching)
    }

    @Test
    func `it turns itself off when the household profile's main account is gone`() {
        #expect(R.offReason(kidsSetting, profiles: [kids], deviceHasPasscode: true) == .householdMainGone)
        #expect(R.offReason(kidsSetting, profiles: [main, kids], deviceHasPasscode: true) == nil)
    }

    @Test
    func `passcode removed beats the household reasons`() {
        let unlisted = OpenStraightIntoProfile(id: kids.id, type: .restricted, listedByHousehold: false)
        #expect(R.offReason(kidsSetting, profiles: [main, unlisted], deviceHasPasscode: false) == .passcodeRemoved)
        #expect(R.offReason(kidsSetting, profiles: [unlisted], deviceHasPasscode: false) == .passcodeRemoved)
        #expect(R.offReason(kidsSetting, profiles: [unlisted], deviceHasPasscode: true) == .householdMainGone)
    }

    @Test
    func `stored ids with dashes or capitals still match`() {
        let dashed = OpenStraightIntoProfile(id: "22222222-2222-2222-2222-222222222222", type: .restricted, listedByHousehold: true)
        let dashedMain = OpenStraightIntoProfile(id: "11111111-1111-1111-1111-111111111111", type: .full)
        #expect(R.offReason(kidsSetting, profiles: [dashedMain, dashed], deviceHasPasscode: true) == nil)
        #expect(
            R.launch(kidsSetting, lock: nil, profiles: [dashedMain, dashed], deviceHasPasscode: true)
                == .householdProfile(id: kids.id, mainID: main.id)
        )
        let upper = OpenStraightIntoProfile(id: "ABCDEF", type: .restricted)
        let lower = R.setting(profileID: "abcdef", type: .restricted, householdMainID: nil)
        #expect(R.offReason(lower, profiles: [upper], deviceHasPasscode: true) == nil)
    }

    @Test
    func `the footer and PIN prompts`() {
        #expect(
            R.footer(device: "iPad")
                == "At launch and after time away, Starkfin opens this profile on this iPad without Who's Watching or its PIN. Switch user still works, and changes in Settings still ask for their PINs."
        )
        #expect(R.profilePinPrompt(name: "Mia") == "Enter Mia's PIN to open straight into it")
        #expect(R.householdPinPrompt == "Enter the household PIN to open straight into this profile")
    }
}
