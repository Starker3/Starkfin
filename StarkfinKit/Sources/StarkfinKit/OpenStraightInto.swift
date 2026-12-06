//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// "Open straight into {profile}" on this device (NER-956; owner D4, D7): at launch and after the inactivity
/// threshold, the app opens this profile without Who's Watching or its PIN. Per device, off by default, one
/// profile at a time. Stored on the device only (`Defaults`, `.appSuite`): never synced, never sent to the server.
/// Its keys are stored, so don't rename them.
public struct OpenStraightInto: Codable, Equatable, Sendable {

    public let profileID: String
    /// The profile's type when it was turned on: a change of type turns it off.
    public let type: ProfileType
    /// A household profile's main account. `nil` for every other profile.
    public let householdMainID: String?

    public init(profileID: String, type: ProfileType, householdMainID: String? = nil) {
        self.profileID = profileID
        self.type = type
        self.householdMainID = householdMainID
    }

    public var isHouseholdProfile: Bool {
        householdMainID != nil
    }
}

/// A PIN that turning the setting on asks for, in this order.
public enum OpenStraightIntoPin: Equatable, Sendable {

    /// The profile's own PIN: its PIN on this device, a household main's household PIN, or a household profile's
    /// PIN on the server.
    case profilePin
    /// A household profile's household PIN: its main account's.
    case householdPin
}

/// What turning the setting on needs.
public enum OpenStraightIntoTurnOn: Equatable, Sendable {

    /// The device has no passcode, which is what protects it (owner D7): `OpenStraightIntoRules.noPasscodeMessage`.
    case refusedNoPasscode
    /// These PINs, in order. None: it turns on straight away.
    case askPins([OpenStraightIntoPin])
}

/// Where a launch, or a return after the inactivity threshold, lands.
public enum OpenStraightIntoLaunch: Equatable, Sendable {

    case whosWatching
    /// The profile lock wins: the locked profile.
    case lockedProfile(id: String)
    /// The profile, without Who's Watching or its PIN.
    case profile(id: String)
    /// A household profile, resuming the sign-in its last `/switch` gave, as a locked relaunch does (iOS foundation
    /// plan, ruling R3). Only while its main account's password sign-in is still on the device.
    case householdProfile(id: String, mainID: String)
}

/// Why the setting turned itself off.
public enum OpenStraightIntoOff: Equatable, Sendable {

    /// The profile was signed out or deleted on this device.
    case profileGone
    /// The profile's type changed.
    case typeChanged
    /// The device passcode was removed (checked at launch).
    case passcodeRemoved
    /// A household profile's main account is no longer signed in on this device.
    case householdMainGone
    /// Homestead no longer lists the household profile.
    case householdProfileUnlisted
}

/// A stored profile, as the setting's checks see it.
public struct OpenStraightIntoProfile: Equatable, Sendable {

    public let id: String
    /// `nil` until the profile has chosen its type.
    public let type: ProfileType?
    /// A household profile: whether its main account's last Homestead list still has it. `nil` when there's no list
    /// to go by, which never turns the setting off.
    public let listedByHousehold: Bool?

    public init(id: String, type: ProfileType?, listedByHousehold: Bool? = nil) {
        self.id = id
        self.type = type
        self.listedByHousehold = listedByHousehold
    }
}

/// What coming back after the inactivity threshold does with the setting on. Only asked once the re-ask is due
/// (`InactivityCheck`), which it never is while a profile is locked (`ProfileLockRules.runsReAsk`).
public enum OpenStraightIntoComeBack: Equatable, Sendable {

    /// The profile that opens straight in is already signed in: nothing changes.
    case stay
    /// Who's Watching, as without the setting.
    case whosWatching
    /// Sign out, then open this.
    case open(OpenStraightIntoLaunch)
}

/// The rules for "Open straight into {profile}" (NER-956). The Apple TV and Samsung apps can use them later.
public enum OpenStraightIntoRules {

    // MARK: - Text

    public static func title(name: String) -> String {
        "Open straight into \(name)"
    }

    public static func footer(device: String) -> String {
        "At launch and after time away, Starkfin opens this profile on this \(device) without Who's Watching or its PIN. Switch user still works, and changes in Settings still ask for their PINs."
    }

    /// Owner D7: the device passcode is what protects a lost phone that opens straight into a profile.
    public static func noPasscodeMessage(device: String) -> String {
        "Set a passcode on this \(device) first. It's what protects Starkfin when it opens straight into your profile."
    }

    public static func profilePinPrompt(name: String) -> String {
        "Enter \(name)'s PIN to open straight into it"
    }

    public static let householdPinPrompt = "Enter the household PIN to open straight into this profile"

    // MARK: - Turning on

    /// Refused without a device passcode. Otherwise the profile's PIN when it has one, and for a household profile
    /// the household PIN when there is one; a profile without a PIN turns it on without one.
    public static func turnOn(
        isHouseholdProfile: Bool,
        profileHasPin: Bool,
        householdHasPin: Bool,
        deviceHasPasscode: Bool
    ) -> OpenStraightIntoTurnOn {
        guard deviceHasPasscode else { return .refusedNoPasscode }

        var pins: [OpenStraightIntoPin] = []
        if profileHasPin {
            pins.append(.profilePin)
        }
        if isHouseholdProfile, householdHasPin {
            pins.append(.householdPin)
        }
        return .askPins(pins)
    }

    /// The setting for `profileID`. There's one per device, so storing it replaces any other profile's.
    public static func setting(profileID: String, type: ProfileType, householdMainID: String?) -> OpenStraightInto {
        OpenStraightInto(profileID: profileID, type: type, householdMainID: householdMainID)
    }

    public static func isOn(_ setting: OpenStraightInto?, for profileID: String) -> Bool {
        guard let setting else { return false }

        return HouseholdRules.sameID(setting.profileID, profileID)
    }

    // MARK: - Turning itself off

    /// Why the setting no longer holds, checked in this order, or `nil` while it does.
    public static func offReason(
        _ setting: OpenStraightInto,
        profiles: [OpenStraightIntoProfile],
        deviceHasPasscode: Bool
    ) -> OpenStraightIntoOff? {
        guard let profile = profiles.first(where: { HouseholdRules.sameID($0.id, setting.profileID) }) else {
            return .profileGone
        }
        guard profile.type == setting.type else { return .typeChanged }
        guard deviceHasPasscode else { return .passcodeRemoved }

        if let mainID = setting.householdMainID,
           !profiles.contains(where: { HouseholdRules.sameID($0.id, mainID) })
        {
            return .householdMainGone
        }

        if setting.isHouseholdProfile, profile.listedByHousehold == false {
            return .householdProfileUnlisted
        }
        return nil
    }

    // MARK: - Launch

    /// `lock` is the lock in force (`ProfileLockRules.activeLock`): it wins. Then the setting, while it holds. A
    /// household profile also needs its main account still on the device (the household sign-in rule).
    public static func launch(
        _ setting: OpenStraightInto?,
        lock: ProfileLock?,
        profiles: [OpenStraightIntoProfile],
        deviceHasPasscode: Bool
    ) -> OpenStraightIntoLaunch {
        if let lock {
            return .lockedProfile(id: lock.profileID)
        }
        guard let setting, offReason(setting, profiles: profiles, deviceHasPasscode: deviceHasPasscode) == nil else {
            return .whosWatching
        }
        guard let mainID = setting.householdMainID else {
            return .profile(id: setting.profileID)
        }
        guard profiles.contains(where: { HouseholdRules.sameID($0.id, mainID) }) else {
            return .whosWatching
        }

        return .householdProfile(id: setting.profileID, mainID: mainID)
    }

    /// After the inactivity threshold: stay when the profile that opens straight in is signed in already, open it
    /// when someone else is (Switch user) or nobody is, and Who's Watching otherwise.
    public static func afterInactivity(
        _ setting: OpenStraightInto?,
        lock: ProfileLock?,
        profiles: [OpenStraightIntoProfile],
        deviceHasPasscode: Bool,
        signedInProfileID: String?
    ) -> OpenStraightIntoComeBack {
        let target = launch(setting, lock: lock, profiles: profiles, deviceHasPasscode: deviceHasPasscode)

        switch target {
        case .whosWatching:
            return .whosWatching
        case let .lockedProfile(id), let .profile(id), let .householdProfile(id, _):
            if let signedInProfileID, HouseholdRules.sameID(signedInProfileID, id) {
                return .stay
            }
            return .open(target)
        }
    }
}
