//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinDeviceSettings.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import Foundation
import StarkfinKit

extension Defaults.Keys {

    /// Set once the Full profile's settings have been copied into the shared ones (`StarkfinDeviceSettings`).
    static let starkfinDeviceSettingsMigrated = Key<Bool>("starkfinDeviceSettingsMigrated", default: false, suite: .appSuite)
}

/// Settings only a Full profile can change apply to every profile on this TV (NER-847): upstream's per-user
/// settings (`Defaults.Keys.UserKey`) live in `UserDefaults.starkfinDeviceSettings`, and the Full-only stored
/// values (`StoredValues.Keys.SettingKey`) under one shared owner.
///
/// Before that they were per profile, so the first launch copies one Full profile's choices across once
/// (`ProfileTypeRules.deviceSettingsSource`), and nobody loses what they had set. The per-profile copies are
/// left in place, unused.
enum StarkfinDeviceSettings {

    /// Run after the data stack is set up and before any setting is read.
    static func migrateIfNeeded() {
        guard !Defaults[.starkfinDeviceSettingsMigrated] else { return }

        defer { Defaults[.starkfinDeviceSettingsMigrated] = true }

        // Profiles from before profile types get their type first. Otherwise none is Full yet, nothing is
        // copied and the flag still stops this from running again (NER-867 L1).
        StarkfinProfileStore.migrate()

        let lastSignedInID: String? = switch Defaults[.lastSignedInUserID] {
        case let .signedIn(userID): userID
        case .signedOut: nil
        }

        guard let sourceID = ProfileTypeRules.deviceSettingsSource(
            lastSignedInID: lastSignedInID,
            in: StarkfinProfileStore.summaries
        ) else { return }

        copyUserDefaults(from: sourceID)
        copyStoredSettings(from: sourceID)
    }

    /// Upstream's per-user suite is named by the user id and holds only `UserKey` settings.
    private static func copyUserDefaults(from sourceID: String) {
        guard let values = UserDefaults.standard.persistentDomain(forName: sourceID) else { return }

        let shared = UserDefaults.starkfinDeviceSettings
        for (key, value) in values where shared.object(forKey: key) == nil {
            shared.set(value, forKey: key)
        }
    }

    /// The stored values that `StoredValues.Keys.SettingKey` shares, with their upstream defaults.
    private static func copyStoredSettings(from sourceID: String) {
        copy("customDeviceProfiles", default: [CustomDeviceProfile](), from: sourceID)
        copy("enabledTrailers", default: TrailerSelection.all, from: sourceID)
        copy("itemViewAttributes", default: ItemViewAttribute.allCases, from: sourceID)
        copy("previewImageScrubbing", default: PreviewImageScrubbingOption.trickplay(fallbackToChapters: false), from: sourceID)
        copy("forceDVTranscode", default: false, from: sourceID)
        copy("forceHDRTranscode", default: false, from: sourceID)
        copy("forceSubtitleBurnIn", default: false, from: sourceID)
    }

    private static func copy(_ field: String, default defaultValue: some Storable, from sourceID: String) {
        let value = StoredValues[StoredValues.Keys.UserKey(ownerID: sourceID, field: field, default: defaultValue)]

        StoredValues[StoredValues.Keys.UserKey(
            ownerID: StoredValues.Keys.starkfinDeviceSettingsOwnerID,
            field: field,
            default: defaultValue
        )] = value
    }
}
