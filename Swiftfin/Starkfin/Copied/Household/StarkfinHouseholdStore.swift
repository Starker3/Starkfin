//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdStore.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import StarkfinKit

/// An account's household as last seen (`nil` until Homestead has been asked). A wrapper, since `StoredValues`
/// has no optional values.
struct StarkfinStoredHousehold: Storable, Equatable {

    var record: HouseholdRecord?
}

extension StoredValues.Keys.User {

    /// What `GET /plugins/homestead/list` last said for this account (household profiles spec 3). It's in the
    /// account's own stored data, so deleting the account deletes it.
    static func starkfinHousehold(id: String) -> StoredValues.Key<StarkfinStoredHousehold> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinHousehold", default: StarkfinStoredHousehold())
    }

    /// The main account a household profile belongs to. Empty for every other profile.
    static func starkfinHouseholdMainID(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinHouseholdMainID", default: "")
    }
}

extension UserState {

    /// Set on a household profile opened on this TV: it's only ever opened through `/switch` with this
    /// main account's sign-in (owner rule 2).
    var starkfinHouseholdMainID: String? {
        get {
            let mainID = StoredValues[.User.starkfinHouseholdMainID(id: id)]
            return mainID.isEmpty ? nil : mainID
        }
        nonmutating set {
            StoredValues[.User.starkfinHouseholdMainID(id: id)] = newValue ?? ""
        }
    }

    var starkfinIsHouseholdProfile: Bool {
        starkfinHouseholdMainID != nil
    }
}

extension Notifications.Key {

    /// An account's household record changed. The payload is the account's id.
    static var starkfinHouseholdDidChange: Key<String> {
        Key("starkfinHouseholdDidChange")
    }
}

/// Households on this TV (household profiles spec 3): one cached record per signed-in account, refreshed
/// quietly after a password sign-in and when Who's Watching appears. Without Homestead every record is absent
/// or missing, and nothing else here has any effect (owner rule 1).
enum StarkfinHouseholdStore {

    private static let logger = Logger.swiftfin()

    // MARK: - Records

    static func record(for accountID: String) -> HouseholdRecord? {
        StoredValues[.User.starkfinHousehold(id: accountID)].record
    }

    static func setRecord(_ record: HouseholdRecord?, for accountID: String) {
        StoredValues[.User.starkfinHousehold(id: accountID)] = StarkfinStoredHousehold(record: record)
    }

    static func server(for user: UserState) -> ServerState? {
        StoredValues[.Server.servers].first { $0.id == user.serverID }
    }

    /// The accounts signed in with a password: every stored profile that isn't a household profile.
    static func accounts(serverID: String? = nil) -> [UserState] {
        StarkfinProfileStore.users.filter { user in
            !user.starkfinIsHouseholdProfile && (serverID == nil || user.serverID == serverID)
        }
    }

    /// Each account's record, by account id.
    static func records(serverID: String? = nil) -> [String: HouseholdRecord] {
        var records: [String: HouseholdRecord] = [:]
        for account in accounts(serverID: serverID) {
            if let record = record(for: account.id) {
                records[account.id] = record
            }
        }
        return records
    }

    static func storedProfiles(_ users: [UserState]) -> [StoredProfile] {
        users.map { StoredProfile(id: $0.id, householdMainID: $0.starkfinHouseholdMainID) }
    }

    /// The tile of a household profile in a household on this TV with Homestead there, available or not.
    /// `nil` for every other profile.
    static func tile(forProfileID profileID: String, serverID: String) -> HouseholdTile? {
        let tiles = HouseholdRules.tiles(
            stored: storedProfiles(StarkfinProfileStore.users.filter { $0.serverID == serverID }),
            records: records(serverID: serverID)
        )

        for case let .household(tile) in tiles where HouseholdRules.sameID(tile.profileID, profileID) {
            return tile
        }
        return nil
    }

    /// `/switch` answered 401: the main account must sign in again (spec 4).
    static func markSignInRefused(mainID: String) {
        guard var record = record(for: mainID), !record.mainSignInRefused else { return }

        record.mainSignInRefused = true
        setRecord(record, for: mainID)
        Notifications[.starkfinHouseholdDidChange].post(mainID)
    }

    // MARK: - Refresh

    /// Numbers each refresh as it starts, so an older answer never lands after a newer one.
    @MainActor
    private static var lastRefreshStarted = 0

    /// The newest refresh applied, by account id.
    @MainActor
    private static var lastRefreshApplied: [String: Int] = [:]

    /// Asks Homestead for `accountID`'s household, quietly: a short timeout, never an error shown, never a
    /// sign-out. A missing sign-in counts as refused. Returns how `/list` ended (`nil` when it wasn't asked);
    /// an answer that a newer refresh's answer beat is returned but not applied.
    ///
    /// `accessToken`: a sign-in to ask with instead of the stored one, kept in memory only (NER-1014).
    @MainActor
    @discardableResult
    static func refresh(accountID: String, accessToken: String? = nil) async -> HouseholdListOutcome? {
        guard let account = StarkfinProfileStore.users.first(where: { $0.id == accountID }),
              !account.starkfinIsHouseholdProfile,
              let server = server(for: account)
        else { return nil }

        lastRefreshStarted += 1
        let ticket = lastRefreshStarted

        let outcome: HouseholdListOutcome
        if let client = accessToken.map({ HomesteadClient(server: server, accessToken: $0) })
            ?? HomesteadClient(account: account, server: server)
        {
            do {
                outcome = try await .rows(client.list())
            } catch {
                outcome = HomesteadClient.status(of: error).map(HouseholdListOutcome.status) ?? .unreachable
            }
        } else {
            outcome = .status(401)
        }

        // A newer refresh for this account has already answered: this older answer would undo it.
        guard ticket > lastRefreshApplied[accountID, default: 0] else { return outcome }

        lastRefreshApplied[accountID] = ticket

        // The account's administrator flag follows the server's answer (owner, 16 Nov): one made non-admin after
        // it signed in here becomes a household main before it next signs in, everywhere that reads the flag.
        let cachedAdministrator = account.data.policy?.isAdministrator == true
        let isAdministrator = HouseholdRules.isAdministrator(after: outcome, accountID: accountID, cached: cachedAdministrator)
        if isAdministrator != cachedAdministrator, account.data.policy != nil {
            var data = account.data
            data.policy?.isAdministrator = isAdministrator
            account.data = data
        }

        let previous = record(for: accountID)
        let updated = HouseholdRules.record(after: outcome, accountID: accountID, previous: previous)

        let changed = updated != previous

        if changed {
            setRecord(updated, for: accountID)

            // A Full household profile's PIN removed, or the profile deleted, on any device removes a way out
            // of the lock (spec 5).
            StarkfinHouseholdLock.apply(HouseholdLockRules.removedWayOuts(
                previous: previous,
                current: updated,
                types: StarkfinHouseholdLock.types(previous.map { [accountID: $0] } ?? [:])
            ))
        }

        // Only a fresh answer may rename or remove profiles; `removeOrphans` itself checks it's a main
        // account's accepted list (an administrator's has no main, D15). This runs even when the record is
        // unchanged (P19), so a removal that failed is retried on the next refresh.
        if case .rows = outcome, let updated {
            renameProfiles(record: updated)
            // Not awaited: confirming a missing profile asks the server, and callers of `refresh` (a PIN check
            // among them) shouldn't wait for that (NER-1015).
            Task { @MainActor in
                await removeOrphans(mainID: accountID)
            }
            // A main account's PIN removed in Homestead's web page goes from this TV too (owner, 15 Nov).
            StarkfinHouseholdMainPin.followRemovedPin(accountID: accountID, previous: previous)
        }

        guard changed else { return outcome }

        logger.info(
            "Household record updated",
            metadata: [
                "homestead": .string(updated?.homestead.rawValue ?? "unknown"),
                "profiles": .stringConvertible(updated?.profiles.count ?? 0),
            ]
        )
        Notifications[.starkfinHouseholdDidChange].post(accountID)
        return outcome
    }

    /// Every account on `serverID`, in parallel (plan D7).
    @MainActor
    static func refreshAll(serverID: String) async {
        let ids = accounts(serverID: serverID).map(\.id)

        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask {
                    _ = await refresh(accountID: id)
                }
            }
        }
    }

    /// A household profile renamed on another device takes its new name here too (plan D1).
    private static func renameProfiles(record: HouseholdRecord) {
        let users = StarkfinProfileStore.users
        // Keyed by the id as stored and by its normalised form, so the rules' lookups match either way (P20).
        var storedNames: [String: String] = [:]
        for user in users {
            storedNames[user.id] = user.username
            storedNames[HouseholdRules.normalizedID(user.id)] = user.username
        }
        let renamed = HouseholdRules.renamedProfiles(record: record, stored: storedProfiles(users), storedNames: storedNames)
        guard !renamed.isEmpty else { return }

        StoredValues[.User.users] = users.map { user in
            guard let name = renamed[user.id] ?? renamed[HouseholdRules.normalizedID(user.id)] else { return user }

            return UserState(id: user.id, serverID: user.serverID, username: name)
        }
    }

    /// Households whose missing profiles are being checked with the server (NER-1015). A refresh meanwhile skips
    /// its check; the next refresh checks again.
    @MainActor
    private static var orphanChecksRunning: Set<String> = []

    /// Household profiles deleted on another device leave this TV too, with their sign-ins (plan D6). The
    /// profile that's signed in stays until its next server call fails (spec 7). Only after a fresh `/list`
    /// accepted for a main account: Homestead there, the sign-in not refused, and a main row (never an
    /// administrator's or empty record, D15), whoever calls it.
    ///
    /// A profile missing from the list is only removed once the server confirms it's gone: its own sign-in is
    /// refused (NER-1015). Until then it stays, hidden from Who's Watching (tiles come from the list), so a list
    /// that wrongly leaves it out doesn't delete it, its sign-in or its PIN to leave.
    @MainActor
    static func removeOrphans(mainID: String) async {
        // One check per household at a time: overlapping refreshes would otherwise delete the same profile twice.
        guard orphanChecksRunning.insert(mainID).inserted else { return }

        defer { orphanChecksRunning.remove(mainID) }

        guard let record = record(for: mainID),
              record.homestead == .present,
              !record.mainSignInRefused,
              record.main != nil
        else { return }

        let users = StarkfinProfileStore.users
        let orphans = HouseholdRules.orphanedProfiles(mainID: mainID, record: record, stored: storedProfiles(users))
        let currentID = Container.shared.currentUserSession()?.user.id

        let candidates = users.filter { orphans.contains($0.id) && $0.id != currentID }
        guard !candidates.isEmpty else { return }

        // The server's word on each, asked together.
        let gone = await withTaskGroup(of: (String, Bool).self) { group in
            for user in candidates {
                group.addTask { @MainActor in
                    await (user.id, HouseholdRules.removesMissingProfile(ownSignInStatus: ownSignInStatus(of: user)))
                }
            }

            var gone: Set<String> = []
            for await (id, removes) in group where removes {
                gone.insert(id)
            }
            return gone
        }

        if gone.count < candidates.count {
            logger.info("A household profile missing from the list stays until the server confirms it's gone")
        }

        // Read again: while the server was asked, the profile may have been removed or opened.
        let stillCurrentID = Container.shared.currentUserSession()?.user.id
        for user in StarkfinProfileStore.users where gone.contains(user.id) && user.id != stillCurrentID {
            do {
                try user.delete()
                Notifications[.starkfinDidDeleteProfile].post(user.id)
            } catch {
                logger.error("Couldn't remove a deleted household profile", metadata: ["error": .string(error.localizedDescription)])
            }
        }
    }

    /// `/Users/Me` with `user`'s own sign-in: 200, the refusal's status, or `nil` for no answer or no sign-in here.
    @MainActor
    private static func ownSignInStatus(of user: UserState) async -> Int? {
        guard let server = server(for: user),
              let token = Container.shared.keychainService().get("\(user.id)-accessToken"), !token.isEmpty
        else { return nil }

        do {
            _ = try await HomesteadClient(server: server, accessToken: token).currentUser()
            return 200
        } catch {
            return HomesteadClient.status(of: error)
        }
    }

    // MARK: - Opened profiles

    /// Stores a household profile after `/switch` as an ordinary stored profile (spec 2): its fresh
    /// sign-in in the Keychain, its `UserDto`, no local PIN (its PIN is on the server), and its main account.
    /// Restricted unless the parent chose otherwise (spec 5).
    @discardableResult
    static func saveOpenedProfile(
        id: String,
        name: String,
        mainID: String,
        server: ServerState,
        accessToken: String,
        data: UserDto
    ) -> UserState {
        let user = UserState(id: id, serverID: server.id, username: name)

        var users = StoredValues[.User.users]
        users.removeAll { $0.id == id }
        users.append(user)
        StoredValues[.User.users] = users

        var servers = StoredValues[.Server.servers]
        if let index = servers.firstIndex(where: { $0.id == server.id }), !servers[index].userIDs.contains(id) {
            let existing = servers[index]
            servers[index] = ServerState(
                urls: existing.urls,
                currentURL: existing.currentURL,
                name: existing.name,
                id: existing.id,
                userIDs: existing.userIDs.appending(id)
            )
            StoredValues[.Server.servers] = servers
        }

        user.accessToken = accessToken
        user.data = data
        user.accessPolicy = .none
        user.starkfinHouseholdMainID = mainID
        if user.starkfinProfileType == nil {
            user.starkfinProfileType = .restricted
        }
        user.starkfinIsNewProfile = false

        return user
    }
}
