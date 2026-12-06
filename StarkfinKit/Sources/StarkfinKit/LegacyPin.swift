//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Whose leftover PIN it is, which decides who can change it and where.
public enum LegacyPinOwner: Equatable, Sendable {

    /// The profile's own PIN, told to that profile. A Restricted profile can't change its own (a Full profile does).
    case own(canChange: Bool)
    /// A Restricted profile's PIN, on its page in Settings > Profiles, where it's changed.
    case profile(name: String)
    /// A Full profile's PIN, which only it changes (in its own Settings): on its page in Settings > Profiles, or used
    /// by someone else to unlock the profile lock or approve a Full profile.
    case fullProfile(name: String)
    /// The profile lock's Lock PIN.
    case lockPin
    /// A PIN that can't be tied to one profile (two Full profiles share it): nobody is named.
    case unnamed
}

/// Every new or changed PIN is 4 digits since 15 Nov (`PinLength`), but a PIN stored before can still be 6 digits
/// and keeps working. It says so after it's used, and its row in Settings says so until it's changed (owner, 26 Nov;
/// NER-1041). Only PINs stored on the device: the household PIN and household profiles' PINs are on Homestead,
/// which has always taken 4 digits only.
///
/// No text gives the PIN's length: a stored PIN's length is never shown (`PinDots`).
public enum LegacyPinRules {

    /// A stored PIN, or one that just matched it, from before every PIN was 4 digits.
    public static func isLegacy(_ pin: String?) -> Bool {
        guard let pin, !pin.isEmpty else { return false }

        return pin.count != PinLength.default.rawValue
    }

    /// The toast after a leftover PIN was used successfully.
    public static func usedNotice(_ owner: LegacyPinOwner) -> String {
        switch owner {
        case .own(canChange: true), .profile, .unnamed:
            "\(subject(owner)) is from before every PIN was 4 digits. Change it to a 4-digit PIN in Settings."
        case .own(canChange: false), .fullProfile:
            rowWarning(owner)
        case .lockPin:
            "\(subject(owner)) is from before every PIN was 4 digits. Change it to a 4-digit PIN in Settings > Profiles."
        }
    }

    /// Whose leftover PIN just unlocked the profile lock: the Lock PIN, else the one Full profile with that PIN (only
    /// Full profiles' PINs unlock, so a Restricted one sharing it is never named), else nobody; `nil` when none of
    /// them has it.
    public static func unlockOwner(isLockPin: Bool, fullProfilesWithPin names: [String]) -> LegacyPinOwner? {
        if isLockPin {
            return .lockPin
        }

        switch names.count {
        case 0: return nil
        case 1: return .fullProfile(name: names[0])
        default: return .unnamed
        }
    }

    /// The PIN row's value: On, Off, or what to do with a leftover PIN.
    public static func rowValue(isOn: Bool, isLegacy: Bool) -> String {
        guard isOn else { return "Off" }

        return isLegacy ? "Change to 4 digits" : "On"
    }

    /// The warning under a leftover PIN's row in Settings.
    public static func rowWarning(_ owner: LegacyPinOwner) -> String {
        switch owner {
        case .own(canChange: false):
            "\(subject(owner)) is from before every PIN was 4 digits. A Full profile can change it to 4 digits in Settings > Profiles."
        case let .fullProfile(name):
            "\(subject(owner)) is from before every PIN was 4 digits. \(name) can change it to 4 digits in Settings."
        case .own(canChange: true), .profile, .lockPin, .unnamed:
            "\(subject(owner)) is from before every PIN was 4 digits. Change it to a 4-digit PIN."
        }
    }

    private static func subject(_ owner: LegacyPinOwner) -> String {
        switch owner {
        case .own: "Your PIN"
        case let .profile(name), let .fullProfile(name): "\(name)'s PIN"
        case .lockPin: "The Lock PIN"
        case .unnamed: "This PIN"
        }
    }
}
