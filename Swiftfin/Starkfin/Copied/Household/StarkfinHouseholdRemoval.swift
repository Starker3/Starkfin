//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdRemoval.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import Logging
import StarkfinKit

/// What goes with a profile removed from this TV (household profiles spec 7), captured by `UserState.delete`
/// before anything is deleted:
/// - its sign-in, which is ended on the server (`POST /Sessions/Logout`);
/// - for a main account, its household profiles stored here, which leave this TV too.
/// Nothing is deleted on the server.
struct StarkfinHouseholdRemoval {

    private static let logger = Logger.swiftfin()

    private let server: ServerState?
    private let accessToken: String?
    private let householdProfiles: [UserState]
    /// A main account's Full household profiles with a PIN, as way outs of the lock that go with it (spec 5).
    private let lockRemovals: [PinRemoval]

    init(removing user: UserState) {
        self.server = StoredValues[.Server.servers].first { HouseholdRules.sameID($0.id, user.serverID) }
        self.accessToken = Container.shared.keychainService().get("\(user.id)-accessToken")
        self.householdProfiles = user.starkfinIsHouseholdProfile
            ? []
            : StarkfinProfileStore.users.filter { HouseholdRules.sameID($0.starkfinHouseholdMainID ?? "", user.id) }

        if user.starkfinIsHouseholdProfile {
            self.lockRemovals = []
        } else {
            let record = StarkfinHouseholdStore.record(for: user.id)
            self.lockRemovals = HouseholdLockRules.wayOutsLeaving(
                with: record,
                types: StarkfinHouseholdLock.types(record.map { [user.id: $0] } ?? [:])
            )
        }
    }

    /// Runs once the profile is deleted. The server call is in the background and never shows an error.
    func finish() {
        if let server, let accessToken {
            Task { @MainActor in
                do {
                    try await HomesteadClient(server: server, accessToken: accessToken).endSession()
                } catch {
                    Self.logger.info(
                        "Couldn't end a removed profile's sign-in on the server",
                        metadata: ["error": .string(error.localizedDescription)]
                    )
                }
            }
        }

        for profile in householdProfiles {
            do {
                try profile.delete()
                Notifications[.starkfinDidDeleteProfile].post(profile.id)
            } catch {
                Self.logger.error(
                    "Couldn't remove a household profile with its main account",
                    metadata: ["error": .string(error.localizedDescription)]
                )
            }
        }

        StarkfinHouseholdLock.apply(lockRemovals)
    }

    /// Whether the signed-in profile is one of `user`'s household profiles. Such a main account can't be
    /// removed: it would take the live session's user and token with it.
    static func hasSignedInHouseholdProfile(_ user: UserState) -> Bool {
        guard !user.starkfinIsHouseholdProfile,
              let mainID = Container.shared.currentUserSession()?.user.starkfinHouseholdMainID
        else { return false }

        return HouseholdRules.sameID(mainID, user.id)
    }

    /// The household's profiles, for the confirmation before its main account is removed. Empty for every
    /// other profile, and without Homestead.
    static func householdProfileNames(of user: UserState) -> [String] {
        guard !user.starkfinIsHouseholdProfile,
              let record = StarkfinHouseholdStore.record(for: user.id),
              record.homestead == .present
        else { return [] }

        return record.profiles.map(\.name)
    }
}
