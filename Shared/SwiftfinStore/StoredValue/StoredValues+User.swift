//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import Foundation
import JellyfinAPI

// TODO: also have matching properties on `UserState` that get/set values
// TODO: cleanup/organize

// MARK: keys

extension StoredValues.Keys {

    /// Construct a key where `ownerID` is the id of the user in the
    /// current user session, or always returns the default if there
    /// isn't a current session user.
    static func CurrentUserKey<Value: Codable>(
        _ name: String? = nil,
        field: String,
        default defaultValue: Value,
        storage: StoredValues.Key<Value>.StorageDestination = .sql,
    ) -> Key<Value> {
        guard let currentUser = Container.shared.currentUserSession()?.user else {
            return Key(always: defaultValue)
        }

        return Key(
            name ?? field,
            ownerID: currentUser.id,
            field: field,
            storage: storage,
            default: defaultValue
        )
    }

    static func UserKey<Value: Codable>(
        _ name: String? = nil,
        ownerID: String,
        field: String,
        default defaultValue: Value
    ) -> Key<Value> {
        Key(
            name ?? field,
            ownerID: ownerID,
            field: field,
            default: defaultValue
        )
    }

    static func UserKey<Value: Codable>(always: Value) -> Key<Value> {
        Key(always: always)
    }

    // Starkfin: the owner of settings shared by every profile on this TV (NER-847).
    static let starkfinDeviceSettingsOwnerID = "starkfin-device-settings"

    /// Starkfin: a setting only a Full profile can change in Settings. On tvOS every profile shares it, since
    /// Restricted profiles can't set their own (NER-847); elsewhere it stays per user, as upstream.
    static func SettingKey<Value: Codable>(field: String, default defaultValue: Value) -> Key<Value> {
        #if os(tvOS)
        UserKey(ownerID: starkfinDeviceSettingsOwnerID, field: field, default: defaultValue)
        #else
        // Starkfin for iOS: shared by every profile on this device, as on tvOS (NER-847, plan ruling R5), so the
        // doc comment above ("on this TV", "elsewhere it stays per user") doesn't hold on iOS. Only settings
        // reachable from Full-only Settings use this; any setting every profile can change stays per profile (R5a).
        UserKey(ownerID: starkfinDeviceSettingsOwnerID, field: field, default: defaultValue)
        #endif
    }
}

// MARK: values

extension LocalUserAccessPolicy: Storable {}
extension UserDto: @retroactive Defaults.Serializable {}
extension UserDto: Storable {}
extension UserState: Defaults.Serializable {}
extension UserState: Storable {}
extension Array: Storable where Element: Storable {}
extension Bool: Storable {}
extension Int: Storable {}
extension String: Storable {}

extension StoredValues.Keys {

    enum User {

        static var users: Key<[UserState]> {
            Key(
                "users",
                ownerID: "swiftfinApp",
                field: "users",
                storage: .sql,
                default: []
            )
        }

        // Doesn't use `CurrentUserKey` because data may be
        // retrieved and stored without a user session
        static func accessPolicy(id: String) -> Key<LocalUserAccessPolicy> {
            UserKey(
                ownerID: id,
                field: "accessPolicy",
                default: .none
            )
        }

        // Doesn't use `CurrentUserKey` because data may be
        // retrieved and stored without a user session
        static func data(id: String) -> Key<UserDto> {
            UserKey(
                ownerID: id,
                field: "userData",
                default: .init()
            )
        }

        static var accessPolicy: Key<LocalUserAccessPolicy> {
            CurrentUserKey(
                field: "currentUserAccessPolicy",
                default: .none
            )
        }

        static func libraryStyle(id: String?) -> Key<LibraryStyle> {
            CurrentUserKey(
                id,
                field: "setting-libraryStyle",
                default: .default
            )
        }

        // TODO: for now, only used for `sortBy` and `sortOrder`. Need to come up with
        //       rules for how stored filters work with libraries that should init
        //       with non-default filters (atow ex: favorites)
        static func libraryFilters(parentID: String?) -> Key<ItemFilterCollection> {
            CurrentUserKey(
                parentID,
                field: "setting-libraryFilters",
                default: ItemFilterCollection.default
            )
        }

        static func pinHint(id: String) -> Key<String> {
            UserKey(
                ownerID: id,
                field: "pinHint",
                default: ""
            )
        }

        static var customDeviceProfiles: Key<[CustomDeviceProfile]> {
            SettingKey(
                field: "customDeviceProfiles",
                default: []
            )
        }

        static var enabledTrailers: Key<TrailerSelection> {
            SettingKey(
                field: "enabledTrailers",
                default: .all
            )
        }

        static var itemViewAttributes: Key<[ItemViewAttribute]> {
            SettingKey(
                field: "itemViewAttributes",
                default: ItemViewAttribute.allCases
            )
        }

        static var previewImageScrubbing: Key<PreviewImageScrubbingOption> {
            SettingKey(
                field: "previewImageScrubbing",
                default: .trickplay(fallbackToChapters: false)
            )
        }

        static var forceDVTranscode: Key<Bool> {
            SettingKey(
                field: "forceDVTranscode",
                default: false
            )
        }

        static var forceHDRTranscode: Key<Bool> {
            SettingKey(
                field: "forceHDRTranscode",
                default: false
            )
        }

        static var forceSubtitleBurnIn: Key<Bool> {
            SettingKey(
                field: "forceSubtitleBurnIn",
                default: false
            )
        }
    }
}
