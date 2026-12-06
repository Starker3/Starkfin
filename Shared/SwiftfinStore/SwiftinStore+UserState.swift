//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CoreStore
import FactoryKit
import Foundation
import JellyfinAPI
import KeychainSwift
import Pulse
import UIKit

extension SwiftfinStore.State {

    struct User: Hashable, Identifiable, Codable {
        let id: String
        let serverID: String
        let username: String
    }
}

extension UserState {

    typealias Key = StoredValues.Key

    var accessToken: String {
        get {
            guard let accessToken = Container.shared.keychainService().get("\(id)-accessToken") else {
                assertionFailure("access token missing in keychain")
                return ""
            }

            return accessToken
        }
        nonmutating set {
            Container.shared.keychainService().set(newValue, forKey: "\(id)-accessToken")
        }
    }

    var data: UserDto {
        get {
            StoredValues[.User.data(id: id)]
        }
        nonmutating set {
            StoredValues[.User.data(id: id)] = newValue
        }
    }

    var pin: String {
        get {
            guard let pin = Container.shared.keychainService().get("\(id)-pin") else {
                assertionFailure("pin missing in keychain")
                return ""
            }

            return pin
        }
        nonmutating set {
            Container.shared.keychainService().set(newValue, forKey: "\(id)-pin")
        }
    }

    var pinHint: String {
        get {
            StoredValues[.User.pinHint(id: id)]
        }
        nonmutating set {
            StoredValues[.User.pinHint(id: id)] = newValue
        }
    }

    var accessPolicy: LocalUserAccessPolicy {
        get {
            StoredValues[.User.accessPolicy(id: id)]
        }
        nonmutating set {
            StoredValues[.User.accessPolicy(id: id)] = newValue
        }
    }
}

extension UserState {

    /// Deletes the model that this state represents and
    /// all settings from `Defaults` `Keychain`, and `StoredValues`
    func delete() throws {
        #if os(tvOS)
        // Starkfin profile lock: the profile as it was, before its type and PIN go (NER-935).
        let starkfinDeleted = starkfinProfileSummary
        // Starkfin household profiles: its sign-in and, for a main account, its household profiles, captured
        // before they go (household profiles spec 7).
        let starkfinRemoval = StarkfinHouseholdRemoval(removing: self)
        #elseif os(iOS)
        // Starkfin for iOS: as on tvOS (NER-935; household profiles spec 7).
        let starkfinDeleted = starkfinProfileSummary
        let starkfinRemoval = StarkfinHouseholdRemoval(removing: self)
        #endif

        var users = StoredValues[.User.users]
        users.removeAll { $0.id == id }
        StoredValues[.User.users] = users

        #if os(tvOS)
        // Starkfin profile lock: its PIN to leave flag goes, and a Full profile with a PIN turns PIN to leave
        // off for everyone. Run once it isn't stored, whatever fails after (NER-935).
        StarkfinProfileLockStore.profilesDeleted([starkfinDeleted])
        #elseif os(iOS)
        // Starkfin for iOS: as on tvOS (NER-935).
        StarkfinProfileLockStore.profilesDeleted([starkfinDeleted])
        #endif

        try deleteSettings()

        var servers = StoredValues[.Server.servers]
        if let index = servers.firstIndex(where: { $0.id == serverID }) {
            let currentServer = servers[index]

            servers[index] = ServerState(
                urls: currentServer.urls,
                currentURL: currentServer.currentURL,
                name: currentServer.name,
                id: currentServer.id,
                userIDs: currentServer.userIDs.filter { $0 != id }
            )

            StoredValues[.Server.servers] = servers
        }

        let keychain = Container.shared.keychainService()
        keychain.delete("\(id)-pin")

        #if os(tvOS)
        // Starkfin: the sign-in goes too, ended on the server first. Until now it was left in the Keychain
        // (household profiles spec 7). A main account's household profiles leave with it.
        keychain.delete("\(id)-accessToken")
        starkfinRemoval.finish()
        #elseif os(iOS)
        // Starkfin for iOS: the sign-in goes too, ended on the server first; a main's household profiles leave with
        // it (household profiles spec 7).
        keychain.delete("\(id)-accessToken")
        starkfinRemoval.finish()
        // Starkfin for iOS: Open straight into this profile ends with it, and a household profile's with its main
        // account (NER-956).
        StarkfinOpenStraightInto.profileRemoved(id)
        #endif
    }

    /// Deletes user settings from `UserDefaults` and `StoredValues`
    func deleteSettings() throws {
        try AnyStoredData.deleteAll(ownerID: id)
        UserDefaults.userSuite(id: id).removeAll()
    }

    /// Must pass the server to create a JellyfinClient
    /// with an access token
    func getUserData(server: ServerState) async throws -> UserDto {
        let client = JellyfinClient(
            configuration: .swiftfinConfiguration(url: server.effectiveServerURL, accessToken: accessToken),
            sessionConfiguration: .swiftfin,
            sessionDelegate: URLSessionProxyDelegate(logger: NetworkLogger.swiftfin())
        )

        let request = Paths.getCurrentUser
        let response = try await client.send(request)

        return response.value
    }

    @MainActor
    func updateUserData(server: ServerState) async throws {
        let users = StoredValues[.User.users]
        guard let currentUser = users.first(where: { $0.id == id }) else { return }

        let userData = try await getUserData(server: server)
        #if os(tvOS)
        // Starkfin: a household profile keeps its Homestead name; its Jellyfin username is "<main>_<name>"
        // (household plan D1).
        let updatedUsername = currentUser.starkfinIsHouseholdProfile ? currentUser.username : (userData.name ?? currentUser.username)
        #else
        // Starkfin for iOS: a household profile keeps its Homestead name, as on tvOS (household plan D1).
        let updatedUsername = currentUser.starkfinIsHouseholdProfile ? currentUser.username : (userData.name ?? currentUser.username)
        #endif

        let updatedUser = UserState(
            id: currentUser.id,
            serverID: currentUser.serverID,
            username: updatedUsername
        )

        StoredValues[.User.users] = users.map { $0.id == id ? updatedUser : $0 }
        StoredValues[.User.data(id: currentUser.id)] = userData
    }

    func profileImageSource(
        client: JellyfinClient
    ) -> ImageSource {
        ImageSource(
            url: client.url(
                with: Paths.getUserImage(
                    parameters: Paths.GetUserImageParameters(
                        userID: id,
                        tag: data.primaryImageTag
                    )
                )
            )
        )
    }
}
