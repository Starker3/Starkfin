//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdLock.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import Logging
import StarkfinKit

/// Household profiles in the profile lock (household profiles spec 5): a Full household profile's PIN is a
/// way out, checked by Homestead with its main account's sign-in. The lock itself is
/// `StarkfinProfileLockStore`. Plan D9: that's all such a PIN does on this TV.
enum StarkfinHouseholdLock {

    private static let logger = Logger.swiftfin()

    /// Each household profile's type, stored on this TV by its id (Restricted unless the parent chose Full),
    /// keyed by `HouseholdRules.normalizedID` as `HouseholdLockRules` looks it up. The type is stored under
    /// the id the profile was saved with, which may be written differently from Homestead's (P20).
    static func types(_ records: [String: HouseholdRecord]) -> [String: ProfileType] {
        let users = StarkfinProfileStore.users
        var types: [String: ProfileType] = [:]

        for member in records.values.flatMap(\.profiles) {
            let ids = [member.id] + users.filter { HouseholdRules.sameID($0.id, member.id) }.map(\.id)
            let type = ids.lazy
                .compactMap { ProfileType(rawValue: StoredValues[.User.starkfinProfileType(id: $0)]) }
                .first

            if let type {
                types[HouseholdRules.normalizedID(member.id)] = type
            }
        }
        return types
    }

    /// The Full household profiles whose PIN unlocks the lock now. Only main accounts stored on this TV with
    /// their sign-in in the Keychain count; `HouseholdLockRules` also needs Homestead there and the sign-in not
    /// refused (P3). Empty without a household (owner rule 1).
    static func serverPinWayOuts() -> [ServerPinWayOut] {
        let records = StarkfinHouseholdStore.records()
        guard !records.isEmpty else { return [] }

        let keychain = Container.shared.keychainService()
        let mainsWithSignIn = Set(
            StarkfinHouseholdStore.accounts()
                .filter { records[$0.id]?.main != nil && !(keychain.get("\($0.id)-accessToken") ?? "").isEmpty }
                .map(\.id)
        )

        return HouseholdLockRules.serverPinWayOuts(records: records, types: types(records), mainsWithSignIn: mainsWithSignIn)
    }

    enum ServerCheck {
        case match
        case wrong
        case tooMany
        case unreachable
    }

    /// Refreshes the main accounts that have a server way out now, so the unlock prompt doesn't trust a
    /// cache that may be days old (Part 2 review I2): a Full profile deleted, its PIN removed, or the main's
    /// sign-in refused takes its way out. No answer keeps the cache. Never signs anyone out.
    /// Household mains whose own PIN the prompt checks on the server are refreshed too (owner, 15 Nov).
    @MainActor
    static func refreshWayOutMains() async {
        await refresh(mainIDs: Set(serverPinWayOuts().map(\.mainID) + StarkfinHouseholdMainPin.lockMains().map(\.id)))
    }

    @MainActor
    private static func refresh(mainIDs: Set<String>) async {
        guard !mainIDs.isEmpty else { return }

        await withTaskGroup(of: Void.self) { group in
            for id in mainIDs {
                group.addTask {
                    _ = await StarkfinHouseholdStore.refresh(accountID: id)
                }
            }
        }
    }

    /// Tries `pin` against each server way out until one accepts it. A 429 from any is "too many".
    ///
    /// - No answer from a server: its other way outs aren't tried, so there's one wait, not one per profile.
    /// - A 401, 403 or 404: that main account is refreshed. A 401 or 403 also skips its other way outs.
    /// - Afterwards, a way out that couldn't be checked and is still a way out makes it "unreachable".
    ///
    /// Neither the PIN nor Homestead's answer is ever logged.
    /// `silentServers` are servers that already gave no answer for this entry: they aren't asked again.
    /// `answers` is each way out's answer in the own-PIN check's terms, for the take-back rule (fix round 1,
    /// I1): a way out that can't be asked with its main's sign-in counts as a refusal.
    @MainActor
    static func verifyOnServer(
        _ pin: String,
        silentServers knownSilent: Set<String> = []
    ) async -> (check: ServerCheck, answers: [HouseholdOwnPinCheck]) {
        var sawTooMany = false
        var unchecked: [ServerPinWayOut] = []
        var answers: [HouseholdOwnPinCheck] = []
        var silentServers = knownSilent
        var refusedMains: Set<String> = []
        var mainsToRefresh: Set<String> = []

        for wayOut in serverPinWayOuts() {
            guard let main = StarkfinHouseholdStore.accounts().first(where: { HouseholdRules.sameID($0.id, wayOut.mainID) }),
                  let server = StarkfinHouseholdStore.server(for: main)
            else {
                unchecked.append(wayOut)
                answers.append(.refused)
                continue
            }
            guard !silentServers.contains(server.id) else {
                unchecked.append(wayOut)
                answers.append(.unreachable)
                continue
            }
            guard !refusedMains.contains(main.id), let client = HomesteadClient(account: main, server: server) else {
                unchecked.append(wayOut)
                answers.append(.refused)
                continue
            }

            do {
                try await client.verifyPin(profileID: wayOut.profileID, pin: pin)
                return (.match, answers + [.match])
            } catch {
                let status = HomesteadClient.status(of: error)
                answers.append(HouseholdLockRules.ownPinCheck(status: status))

                switch status {
                case 400:
                    continue

                case 429:
                    sawTooMany = true
                    continue

                case nil:
                    silentServers.insert(server.id)

                case 401, 403:
                    refusedMains.insert(main.id)
                    mainsToRefresh.insert(main.id)

                case 404:
                    mainsToRefresh.insert(main.id)

                default:
                    break
                }

                // Only the status: a refusal's body is Homestead's and stays out of the log.
                logger.info(
                    "Couldn't check a household PIN for the lock",
                    metadata: ["status": .string(status.map(String.init) ?? "no answer")]
                )
                unchecked.append(wayOut)
            }
        }

        // A refused check means the cache is out of date: the profile went, or the main's sign-in did.
        await refresh(mainIDs: mainsToRefresh)

        if sawTooMany {
            return (.tooMany, answers)
        }

        let wayOutsNow = serverPinWayOuts()
        return (unchecked.contains { wayOutsNow.contains($0) } ? .unreachable : .wrong, answers)
    }

    /// Way outs that went: PIN to leave turns off for every profile, with the notice (spec 5).
    static func apply(_ removals: [PinRemoval]) {
        guard !removals.isEmpty else { return }

        StarkfinProfileLockStore.wayOutsRemoved(removals)
    }
}
