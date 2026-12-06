//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import FactoryKit
import Foundation
import Get
import JellyfinAPI
import Logging
import StarkfinKit

extension StoredValues.Keys.User {

    /// This device's copy of a user's "subtitle mode set in Starkfin" marker (track selection spec, rule 3).
    static func starkfinSubtitleModeMarker(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinSubtitleModeMarker", default: false)
    }

    /// A marker save that failed and is still owed to the server; the next refresh tries again.
    static func starkfinSubtitleModeMarkerSavePending(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinSubtitleModeMarkerSavePending", default: false)
    }
}

/// Starkfin (Apple TV and iOS): the account's subtitle mode and language at play time, and the "set in Starkfin"
/// marker (track selection spec, rules 2.3 and 3). The marker lives in the user's Jellyfin display preferences under
/// Starkfin's client name (`SubtitleModeMarker`), so a mode chosen on the iPhone also counts on the Apple TV.
enum StarkfinSubtitleAccount {

    struct Settings: Equatable {

        var mode: SubtitleRuleMode
        /// The account's subtitle language; `nil` or empty means any language.
        var language: String?
        var isModeSetInStarkfin: Bool
    }

    /// The signed-in user's settings as this device last read them; `nil` without a user or a configuration.
    static var current: Settings? {
        guard let user = Container.shared.currentUserSession()?.user,
              let configuration = user.data.configuration
        else { return nil }

        return Settings(
            mode: configuration.subtitleMode.flatMap { SubtitleRuleMode(rawValue: $0.rawValue) } ?? .default,
            language: configuration.subtitleLanguagePreference,
            isModeSetInStarkfin: StoredValues[.User.starkfinSubtitleModeMarker(id: user.id)]
        )
    }

    /// Reads the account's configuration and the marker afresh, side by side, before a play: a mode changed in
    /// another app counts at once. A failed read keeps the device's copies. A marker save still owed is sent first.
    @MainActor
    static func refresh(_ userSession: UserSession) async {
        let userID = userSession.user.id

        if StoredValues[.User.starkfinSubtitleModeMarkerSavePending(id: userID)] {
            await markModeSetInStarkfin(userSession)
        }

        let client = userSession.client
        async let user = try? client.send(Paths.getCurrentUser).value
        async let preferences = try? client.send(markerReadRequest(userID: userID)).value

        if let configuration = await user?.configuration {
            userSession.user.data.configuration = configuration
        }

        if let data = await preferences {
            StoredValues[.User.starkfinSubtitleModeMarker(id: userID)] = SubtitleModeMarker.cachedValue(
                afterReading: SubtitleModeMarker.customPrefs(fromDisplayPreferencesJSON: data),
                savePending: StoredValues[.User.starkfinSubtitleModeMarkerSavePending(id: userID)]
            )
        }
    }

    /// A subtitle mode row in Starkfin's settings was chosen: sets the marker on this device at once, then on the
    /// server (read, add, write: the server replaces all of the client's entries). A failed save is retried by the
    /// next `refresh`.
    @MainActor
    static func markModeSetInStarkfin(_ userSession: UserSession) async {
        let userID = userSession.user.id
        StoredValues[.User.starkfinSubtitleModeMarker(id: userID)] = true
        StoredValues[.User.starkfinSubtitleModeMarkerSavePending(id: userID)] = true

        do {
            let data = try await userSession.client.send(markerReadRequest(userID: userID)).value
            let customPrefs = SubtitleModeMarker.marking(SubtitleModeMarker.customPrefs(fromDisplayPreferencesJSON: data))

            try await userSession.client.send(Paths.updateDisplayPreferences(
                displayPreferencesID: SubtitleModeMarker.displayPreferencesID,
                userID: userID,
                client: SubtitleModeMarker.client,
                DisplayPreferencesDto(client: SubtitleModeMarker.client, customPrefs: customPrefs)
            ))

            StoredValues[.User.starkfinSubtitleModeMarkerSavePending(id: userID)] = false
        } catch {
            Logger.swiftfin().warning(
                "Couldn't save the subtitle mode marker; the next play tries again",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }

    /// `GET /DisplayPreferences/starkfin?userId=…&client=Starkfin` as raw data (`SubtitleModeMarker.customPrefs`
    /// explains why the SDK's typed request can't be used).
    private static func markerReadRequest(userID: String) -> Request<Data> {
        Request<Data>(
            path: "/DisplayPreferences/\(SubtitleModeMarker.displayPreferencesID)",
            query: [("userId", userID), ("client", SubtitleModeMarker.client)]
        )
    }
}
