//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinLegacyPin.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import StarkfinKit

extension Notifications.Key {

    /// A leftover PIN that isn't 4 digits was just used (NER-1041). The payload is the notice.
    static var starkfinLegacyPinNotice: Key<String> {
        Key("starkfinLegacyPinNotice")
    }
}

/// Leftover PINs from before every PIN was 4 digits (owner, 26 Nov; NER-1041, `LegacyPinRules`): a toast after one
/// is used successfully, and whether a Settings row is marked. Only PINs stored here, a profile's own PIN and the Lock
/// PIN: the household PIN and household profiles' PINs are on Homestead, which has always taken 4 digits only.
enum StarkfinLegacyPin {

    /// The toast's time on screen: it says what to change and where.
    static let noticeDuration: TimeInterval = 8

    /// `user`'s own PIN here is a leftover. Reads the keychain: once per appearance, not per render.
    static func isLegacy(_ user: UserState) -> Bool {
        user.starkfinHasPin && LegacyPinRules.isLegacy(Container.shared.keychainService().get("\(user.id)-pin"))
    }

    /// The Lock PIN is a leftover.
    static var isLockPinLegacy: Bool {
        LegacyPinRules.isLegacy(StarkfinProfileLockStore.lockPin)
    }

    /// Who's told about `user`'s own PIN: a Full profile changes its own, a Restricted one's is changed for it.
    static func ownOwner(_ user: UserState) -> LegacyPinOwner {
        .own(canChange: ProfileTypeRules.canSetOwnPin(ProfileSummary(
            id: user.id,
            type: user.starkfinProfileType,
            isNew: user.starkfinIsNewProfile
        )))
    }

    /// `pin` just matched `user`'s own PIN here: opening the profile, a link, or a Settings prompt.
    static func usedOwnPin(_ pin: String?, of user: UserState) {
        guard user.starkfinHasPin, LegacyPinRules.isLegacy(pin) else { return }

        post(ownOwner(user))
    }

    /// `pin` just matched Full profile `user`'s PIN here, typed to approve a new Full profile.
    static func usedPin(_ pin: String?, of user: UserState) {
        guard user.starkfinHasPin, LegacyPinRules.isLegacy(pin) else { return }

        post(.fullProfile(name: user.username))
    }

    /// `pin` just matched the Lock PIN.
    static func usedLockPin(_ pin: String?) {
        guard LegacyPinRules.isLegacy(pin) else { return }

        post(.lockPin)
    }

    /// `pin` just unlocked the profile lock here: the Lock PIN, or a Full profile's PIN here. Only Full profiles'
    /// PINs unlock, so only they are searched, and one is named only when it alone has that PIN (`unlockOwner`).
    static func usedToUnlock(_ pin: String) {
        guard LegacyPinRules.isLegacy(pin) else { return }

        let keychain = Container.shared.keychainService()
        let fullProfiles = StarkfinProfileStore.users
            .filter { $0.starkfinProfileType == .full && $0.starkfinHasPin && keychain.get("\($0.id)-pin") == pin }
            .map(\.username)

        if let owner = LegacyPinRules.unlockOwner(isLockPin: pin == StarkfinProfileLockStore.lockPin, fullProfilesWithPin: fullProfiles) {
            post(owner)
        }
    }

    private static func post(_ owner: LegacyPinOwner) {
        let notice = LegacyPinRules.usedNotice(owner)

        Task { @MainActor in
            Notifications[.starkfinLegacyPinNotice].post(notice)
        }
    }
}
