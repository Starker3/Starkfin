//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileStore.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation

extension StoredValues.Keys.User {

    /// The profile's type (`ProfileType.rawValue`), stored on the TV. Empty until migrated or chosen.
    static func starkfinProfileType(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinProfileType", default: "")
    }

    /// Set when a profile is added, until it has chosen its type (`StarkfinNewProfileView`).
    static func starkfinIsNewProfile(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinIsNewProfile", default: false)
    }

    /// Set once the profile has seen the notice that no profile on the TV is Full.
    static func starkfinHasSeenNoFullNotice(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinHasSeenNoFullNotice", default: false)
    }

    /// Subtitles for a moment after skipping back. Per profile and off by default; Starkfin follows this
    /// instead of the Apple TV's "Show on Skip Back" accessibility setting.
    static func starkfinSubtitlesOnSkipBack(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinSubtitlesOnSkipBack", default: false)
    }

    /// A `BuiltInAvatar.id`, or empty for the Jellyfin picture.
    static func starkfinAvatar(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinAvatar", default: "")
    }
}

extension UserState {

    /// `nil` until migrated (`StarkfinProfileStore.migrate`) or chosen.
    var starkfinProfileType: ProfileType? {
        get {
            ProfileType(rawValue: StoredValues[.User.starkfinProfileType(id: id)])
        }
        nonmutating set {
            StoredValues[.User.starkfinProfileType(id: id)] = newValue?.rawValue ?? ""
        }
    }

    var starkfinIsNewProfile: Bool {
        get {
            StoredValues[.User.starkfinIsNewProfile(id: id)]
        }
        nonmutating set {
            StoredValues[.User.starkfinIsNewProfile(id: id)] = newValue
        }
    }

    var starkfinHasSeenNoFullNotice: Bool {
        get {
            StoredValues[.User.starkfinHasSeenNoFullNotice(id: id)]
        }
        nonmutating set {
            StoredValues[.User.starkfinHasSeenNoFullNotice(id: id)] = newValue
        }
    }

    var starkfinBuiltInAvatar: BuiltInAvatar? {
        get {
            BuiltInAvatar.stored(StoredValues[.User.starkfinAvatar(id: id)])
        }
        nonmutating set {
            StoredValues[.User.starkfinAvatar(id: id)] = newValue?.id ?? ""
        }
    }

    /// A PIN this profile is asked for: the `requirePin` policy with a PIN in the keychain.
    var starkfinHasPin: Bool {
        accessPolicy == .requirePin && Container.shared.keychainService().get("\(id)-pin") != nil
    }

    var starkfinProfileSummary: ProfileSummary {
        ProfileSummary(
            id: id,
            type: starkfinProfileType,
            isAdministrator: SidebarLayout.isAdministrator(data.policy?.isAdministrator),
            hasPin: starkfinHasPin,
            isNew: starkfinIsNewProfile
        )
    }
}

extension Notifications.Key {

    /// A profile was deleted from Settings > Profiles, so Who's Watching drops its tile.
    static var starkfinDidDeleteProfile: Key<String> {
        Key("starkfinDidDeleteProfile")
    }
}

/// The profiles on this TV, for the type rules (`ProfileTypeRules`).
enum StarkfinProfileStore {

    /// The signed-in profile's skip-back subtitles setting (`MediaPlayerItem`'s replay subtitles).
    @MainActor
    static var showsSubtitlesOnSkipBack: Bool {
        guard let id = Container.shared.currentUserSession()?.user.id else { return false }

        return StoredValues[.User.starkfinSubtitlesOnSkipBack(id: id)]
    }

    /// Every profile on the TV, in the order they were added.
    static var users: [UserState] {
        StoredValues[.User.users]
    }

    static var summaries: [ProfileSummary] {
        users.map(\.starkfinProfileSummary)
    }

    /// The profiles `ProfileTypeRules`' approver and last-Full rules count: household profiles don't (household
    /// ruling P6). Their main account is the Full one, and they're managed from its Settings.
    static var typeRuleSummaries: [ProfileSummary] {
        users.filter { !$0.starkfinIsHouseholdProfile }.map(\.starkfinProfileSummary)
    }

    /// The profiles `typeRuleSummaries` counts that have their own PIN (`starkfinHasOwnPin`): a household main's
    /// household PIN on the server counts before this TV has a copy. Approving a Full profile checks it there
    /// (`StarkfinNewProfileView.approve`), so a main is an approver either way (NER-1006).
    static var ownPinIDs: Set<String> {
        Set(users.filter { !$0.starkfinIsHouseholdProfile && $0.starkfinHasOwnPin }.map(\.id))
    }

    /// Gives profiles from before profile types their type (admin → Full, otherwise Restricted) and
    /// stores it, so a later change of server role doesn't change it.
    static func migrate() {
        let types = ProfileTypeRules.migration(summaries)
        guard !types.isEmpty else { return }

        for user in users {
            if let type = types[user.id] {
                user.starkfinProfileType = type
            }
        }
    }

    /// Marks a profile that's being added or signed in again, so it chooses its type once signed in
    /// (`UserSignInView`).
    static func markNew(userID: String) {
        StoredValues[.User.starkfinIsNewProfile(id: userID)] = true
    }

    /// Clears a forgotten PIN (Settings > Profiles), as Security does when its PIN is turned off, and
    /// its wrong-PIN count, so a new PIN starts with a clean slate.
    static func resetPin(of user: UserState) {
        Container.shared.keychainService().delete("\(user.id)-pin")
        user.accessPolicy = .none
        user.pinHint = ""
        user.starkfinPinIsOutdated = false
        StarkfinPinLimit.reset(user)
        // A PIN kept from the grace in Settings is the old one (owner, 16 Nov).
        StarkfinPinGrace.end(accountID: user.id)
    }

    /// Sets or changes a Restricted profile's PIN from its page in Settings > Profiles (owner, 13 Nov
    /// evening), stored as Security stores a profile's own (`LocalUserSecurityViewModel.set`): the keychain's
    /// `<userId>-pin` and the `requirePin` policy; its length (`starkfinPinLength`) is read from the PIN. A
    /// hint for an older PIN would mislead, so it's cleared, and so is the wrong-PIN count.
    static func setPin(_ pin: String, of user: UserState) {
        Container.shared.keychainService().set(pin, forKey: "\(user.id)-pin")
        user.accessPolicy = .requirePin
        user.pinHint = ""
        user.starkfinPinIsOutdated = false
        StarkfinPinLimit.reset(user)
        // A PIN kept from the grace in Settings is the old one (owner, 16 Nov).
        StarkfinPinGrace.end(accountID: user.id)
    }
}
