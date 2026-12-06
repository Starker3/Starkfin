//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdOpener.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import StarkfinKit

/// Why a household profile didn't open.
enum StarkfinHouseholdOpenError: LocalizedError {

    /// The main account's sign-in is missing or refused: it signs in again (spec 4).
    case mainSignInNeeded(mainUsername: String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case let .mainSignInNeeded(mainUsername): HouseholdCopy.signInAgain(main: mainUsername)
        case let .message(message): message
        }
    }
}

/// Opens a household profile (spec 4), and is the only way one is signed in (owner rule 2):
/// 1. its PIN, if it needs one, on the number keyboard (4 digits, the 4th submits);
/// 2. `POST /plugins/homestead/switch` with the **main account's** stored sign-in;
/// 3. the fresh sign-in stored as the profile's, then the existing session switch.
@MainActor
enum StarkfinHouseholdOpener {

    private static let logger = Logger.swiftfin()

    /// The profile `/switch` just opened. `UserSessionManager.signIn(userID:)` takes a household profile only
    /// when it's this one (`checkMaySignIn`), once.
    private static var justOpenedID: String?

    /// - Parameter pin: a PIN already known (a profile just created with it); otherwise it's asked for.
    static func open(
        _ tile: HouseholdTile,
        server: ServerState,
        authenticationAction: LocalUserAuthenticationAction?,
        userSessionManager: UserSessionManager,
        pin knownPin: String? = nil
    ) async throws {
        guard let main = StarkfinProfileStore.users.first(where: { HouseholdRules.sameID($0.id, tile.mainID) }) else {
            throw StarkfinHouseholdOpenError.message(HouseholdCopy.cannotOpenHere)
        }
        guard let client = HomesteadClient(account: main, server: server) else {
            StarkfinHouseholdStore.markSignInRefused(mainID: main.id)
            throw StarkfinHouseholdOpenError.mainSignInNeeded(mainUsername: main.username)
        }

        var pin = knownPin
        if pin == nil, tile.needsPin {
            pin = try await askPin(name: tile.name, authenticationAction: authenticationAction)
        }

        let result = try await switchTo(tile, client: client, main: main, pin: pin, authenticationAction: authenticationAction)

        let data: UserDto
        do {
            data = try await HomesteadClient(server: server, accessToken: result.activeProfileToken).currentUser()
        } catch {
            logger.error("Couldn't read a household profile after /switch", metadata: ["error": .string(error.localizedDescription)])
            throw StarkfinHouseholdOpenError.message(HouseholdCopy.unreachable)
        }

        // The sign-in must be the tile's profile, by Jellyfin's own answer for it (never Homestead's claim), or it
        // could be saved over another stored profile, such as the main (NER-1015). One for another user is ended,
        // unless it's a sign-in stored here (the main's own, echoed back), which must keep working.
        guard let signedInID = data.id,
              HouseholdRules.openedProfileMatches(tileProfileID: tile.profileID, signedInUserID: signedInID)
        else {
            logger.error("Homestead's /switch gave a sign-in for another user; it wasn't saved")
            let keychain = Container.shared.keychainService()
            let isStoredSignIn = StarkfinProfileStore.users.contains { keychain.get("\($0.id)-accessToken") == result.activeProfileToken }
            if !isStoredSignIn {
                try? await HomesteadClient(server: server, accessToken: result.activeProfileToken).endSession()
            }
            throw StarkfinHouseholdOpenError.message(HouseholdCopy.openedAnotherProfile)
        }

        let user = StarkfinHouseholdStore.saveOpenedProfile(
            id: signedInID,
            name: tile.name,
            mainID: main.id,
            server: server,
            accessToken: result.activeProfileToken,
            data: data
        )

        // Used up by this sign-in alone: cleared however it ends, so a later sign-in can't reuse it.
        justOpenedID = user.id
        defer { justOpenedID = nil }

        try await userSessionManager.signIn(userID: user.id)
    }

    /// `/switch` with the main account's sign-in. Sent without a PIN and refused for one, the PIN was set on
    /// another device since the list was cached: the list is refreshed (the tile gets its PIN badge), the PIN
    /// is asked for, and `/switch` is tried once more (spec 4). A second refusal is then a real wrong PIN.
    private static func switchTo(
        _ tile: HouseholdTile,
        client: HomesteadClient,
        main: UserState,
        pin: String?,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> HomesteadSwitchResult {
        do {
            return try await client.switchTo(profileID: tile.profileID, pin: pin)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            guard pin == nil, openFailure(of: error, sentPin: false) == .pinNeeded else {
                throw await failure(error, tile: tile, main: main, sentPin: pin != nil)
            }
        }

        await StarkfinHouseholdStore.refresh(accountID: main.id)
        let newPin = try await askPin(name: tile.name, authenticationAction: authenticationAction)

        do {
            return try await client.switchTo(profileID: tile.profileID, pin: newPin)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw await failure(error, tile: tile, main: main, sentPin: true)
        }
    }

    /// The household PIN on the number keyboard: 4 digits, the 4th submits (owner, 15 Nov). Done with fewer
    /// does nothing (ruling P1), so `/switch` never gets a short PIN.
    static func askPin(name: String, authenticationAction: LocalUserAuthenticationAction?) async throws -> String {
        guard let authenticationAction else { throw StarkfinHouseholdOpenError.message(L10n.unknownError) }

        return try await authenticationAction.starkfinServerPin(reason: HouseholdCopy.pinPrompt(name: name))
    }

    /// A household profile is signed in only straight after `/switch` opened it here (owner rule 2), so no
    /// path can reuse its stored sign-in to open it. Every other profile is untouched.
    static func checkMaySignIn(userID: String) throws {
        guard let user = StarkfinProfileStore.users.first(where: { HouseholdRules.sameID($0.id, userID) }),
              user.starkfinIsHouseholdProfile
        else {
            return
        }
        guard let justOpenedID, HouseholdRules.sameID(justOpenedID, userID) else {
            logger.warning("Refused to sign in a household profile without /switch")
            throw StarkfinHouseholdOpenError.message(HouseholdCopy.cannotOpenHere)
        }

        self.justOpenedID = nil
    }

    private static func openFailure(of error: Error, sentPin: Bool) -> HouseholdOpenFailure {
        let refused = error as? HomesteadHTTPError

        return HouseholdRules.openFailure(
            status: refused?.status,
            refusal: refused?.refusal,
            body: refused?.message,
            sentPin: sentPin
        )
    }

    /// The spec's message for a refused `/switch`. Homestead answers 401 both for a refused main sign-in and for
    /// a profile deleted on another device, so the list is asked again first: only a refused list marks the
    /// household unavailable and asks for the main account's sign-in. Otherwise the refresh has dropped the
    /// profile, and so does a 404.
    private static func failure(_ error: Error, tile: HouseholdTile, main: UserState, sentPin: Bool) async -> StarkfinHouseholdOpenError {
        var failure = openFailure(of: error, sentPin: sentPin)

        if failure == .mainSignInRefused {
            let list = await StarkfinHouseholdStore.refresh(accountID: main.id) ?? .unreachable
            failure = HouseholdRules.refusedSwitch(profileID: tile.profileID, mainID: main.id, list: list)
        }

        switch failure {
        case .mainSignInRefused:
            StarkfinHouseholdStore.markSignInRefused(mainID: main.id)
            return .mainSignInNeeded(mainUsername: main.username)

        case .profileGone:
            // After a 401 the list was just asked; a 404 asks it now.
            if (error as? HomesteadHTTPError)?.status != 401 {
                await StarkfinHouseholdStore.refresh(accountID: main.id)
            }
            return .message(HouseholdCopy.profileGone)

        case .wrongPin:
            return .message(L10n.incorrectPinForUser(tile.name))

        case .tooManyPins:
            return .message(HouseholdCopy.tooManyPins)

        case .pinNeeded:
            // Not reached: the retry always sends a PIN, so its refusal reads as a wrong PIN.
            return .message(HouseholdCopy.cannotOpenHere)

        case .cannotOpenHere:
            return .message(HouseholdCopy.cannotOpenHere)

        case .unreachable:
            return .message(HouseholdCopy.unreachable)

        case let .message(message):
            return .message(message)
        }
    }
}
