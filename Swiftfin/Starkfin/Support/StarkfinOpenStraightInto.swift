//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import Foundation
import LocalAuthentication
import Logging

// StarkfinKit owns the type but can't import Defaults, so the app adds the storage conformance.
extension OpenStraightInto: @retroactive Defaults.Serializable {}

extension Defaults.Keys {

    /// "Open straight into {profile}" on this device (NER-956). Per device and off by default; never synced, never
    /// sent to the server. Defaults observes keys by key path, so the name has no dot.
    static let starkfinOpenStraightInto = Key<OpenStraightInto?>("starkfinOpenStraightInto", suite: .appSuite)
}

/// The app side of `OpenStraightIntoRules` (iOS foundation spec 2, NER-956): reading the device and the stored
/// profiles for the rule, turning the setting on with its checks, and turning it off when it no longer holds.
enum StarkfinOpenStraightInto {

    private static let logger = Logger.swiftfin()

    /// Whether this device has a passcode, which is what protects it (owner D7). Checked at launch, on coming
    /// back, and before turning the setting on.
    static var deviceHasPasscode: Bool {
        #if DEBUG
        // QA only: `-StarkfinQAPasscode YES|NO` stands in for the simulator's passcode (plan ruling R13).
        if let override = UserDefaults.standard.string(forKey: "StarkfinQAPasscode") {
            return override == "YES"
        }
        #endif
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    static var current: OpenStraightInto? {
        Defaults[.starkfinOpenStraightInto]
    }

    /// The sign-ins stored on this device, as the rule sees them: a profile opened here (a household profile only
    /// after its `/switch` here) and every account signed in with a password. Never a household tile that was
    /// never opened here, so a household profile only opens straight in with a session to resume (owner D8). A
    /// main account in this list is its password sign-in still on the device.
    static var profiles: [OpenStraightIntoProfile] {
        StarkfinProfileStore.users.map { user in
            OpenStraightIntoProfile(
                id: user.id,
                type: user.starkfinIsNewProfile ? nil : user.starkfinProfileType,
                listedByHousehold: listedByHousehold(user)
            )
        }
    }

    /// A household profile: whether its main account's last Homestead list still has it. `nil` for any other
    /// profile, or with no list to go by.
    private static func listedByHousehold(_ user: UserState) -> Bool? {
        guard let mainID = user.starkfinHouseholdMainID,
              let record = StarkfinHouseholdStore.record(for: mainID)
        else { return nil }

        switch record.homestead {
        case .absent:
            return false
        case .present:
            return record.profiles.contains { HouseholdRules.sameID($0.id, user.id) }
        }
    }

    // MARK: - Turning itself off

    /// Turns the setting off when it no longer holds (`OpenStraightIntoRules.offReason`): the profile signed out or
    /// deleted, its type changed, the passcode removed, a household profile's main account gone, or Homestead no
    /// longer listing the household profile. Every check of the rule starts here, so a setting that no longer holds
    /// is cleared, never only ignored. Run at launch, on coming back, when Settings shows the row, after a profile
    /// is removed or its type changes, and when a household list changes.
    static func revalidate() {
        guard let setting = current,
              let reason = OpenStraightIntoRules.offReason(setting, profiles: profiles, deviceHasPasscode: deviceHasPasscode)
        else { return }

        Defaults[.starkfinOpenStraightInto] = nil
        logger.info("Open straight into turned itself off", metadata: ["reason": .string(String(describing: reason))])
    }

    /// A profile signed out or deleted on this device (`UserState.delete`): the setting ends with it, and a household
    /// profile's ends with its main account.
    static func profileRemoved(_ profileID: String) {
        guard OpenStraightIntoRules.isOn(current, for: profileID) else {
            revalidate()
            return
        }

        Defaults[.starkfinOpenStraightInto] = nil
        logger.info(
            "Open straight into turned itself off",
            metadata: ["reason": .string(String(describing: OpenStraightIntoOff.profileGone))]
        )
    }

    // MARK: - Launch and coming back

    /// What `UserSessionManager.start()` stores as the launch sign-in: the locked profile, the profile this device
    /// opens straight into, or nobody (Who's Watching). A household profile resumes its stored sign-in (plan
    /// ruling R3).
    static func launchSignInState() -> UserSessionState {
        // Ends a lock that can't hold, as on tvOS; whatever is left in `starkfinProfileLock` is the lock in force.
        _ = StarkfinProfileLockStore.launchSignInState()
        revalidate()

        let launch = OpenStraightIntoRules.launch(
            current,
            lock: Defaults[.starkfinProfileLock],
            profiles: profiles,
            deviceHasPasscode: deviceHasPasscode
        )

        switch launch {
        case let .lockedProfile(id), let .profile(id), let .householdProfile(id, _):
            return .signedIn(userID: id)
        case .whosWatching:
            return .signedOut
        }
    }

    /// After the inactivity threshold, once the re-ask runs (`starkfinShouldShowWhosWatching`, which never runs it
    /// while a profile is locked: `ProfileLockRules.runsReAsk`). `lock` is the lock in force, which still wins.
    static func afterInactivity(signedInProfileID: String?, lock: ProfileLock?) -> OpenStraightIntoComeBack {
        revalidate()

        return OpenStraightIntoRules.afterInactivity(
            current,
            lock: lock,
            profiles: profiles,
            deviceHasPasscode: deviceHasPasscode,
            signedInProfileID: signedInProfileID
        )
    }

    // MARK: - Turning it on and off

    /// The checks, then the setting for `user`, replacing any other profile's. Refused without a passcode. Asks the
    /// profile's PIN when it has one, and a household profile's household PIN too; always asked, with no PIN
    /// grace (plan ruling R4). Throws the message, or `CancellationError` on Cancel.
    @MainActor
    static func turnOn(for user: UserState, authenticationAction: LocalUserAuthenticationAction?) async throws {
        guard !user.starkfinIsNewProfile, let type = user.starkfinProfileType else {
            throw ErrorMessage(L10n.unknownError)
        }

        let main = user.starkfinHouseholdMain
        let check = OpenStraightIntoRules.turnOn(
            isHouseholdProfile: user.starkfinIsHouseholdProfile,
            profileHasPin: user.starkfinAsksOwnPin,
            householdHasPin: main?.starkfinHasOwnPin ?? false,
            deviceHasPasscode: deviceHasPasscode
        )

        switch check {
        case .refusedNoPasscode:
            throw ErrorMessage(OpenStraightIntoRules.noPasscodeMessage(device: StarkfinDevice.name))

        case let .askPins(pins):
            try await StarkfinPinGrace.alwaysAsking {
                for pin in pins {
                    switch pin {
                    case .profilePin:
                        try await StarkfinPinLimit.confirmOwnPin(
                            of: user,
                            reason: OpenStraightIntoRules.profilePinPrompt(name: user.username),
                            authenticationAction: authenticationAction
                        )

                    case .householdPin:
                        guard let main else { throw ErrorMessage(HouseholdCopy.cannotOpenHere) }

                        let confirmed = try await StarkfinHouseholdMainPin.confirmMainPin(
                            main,
                            reason: OpenStraightIntoRules.householdPinPrompt,
                            authenticationAction: authenticationAction
                        )

                        // As the one gate decides after the server check (`StarkfinHouseholdGate`): the server
                        // couldn't check it, so the main's PIN on this device does, and with nothing to check it the
                        // setting stays off (fails closed).
                        let decision = HouseholdGateRules.afterServerCheck(
                            confirmed,
                            hasLocalPin: main.starkfinHasPin,
                            serverSkipsPin: StarkfinHouseholdStore.record(for: main.id)?.main?.bypassPinOnLocalNetwork == true
                        )

                        switch decision {
                        case .allow:
                            break

                        case .checkThisTV:
                            try await StarkfinPinLimit.confirmThisTVPin(
                                of: main,
                                reason: OpenStraightIntoRules.householdPinPrompt,
                                authenticationAction: authenticationAction
                            )

                        case .refuse:
                            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
                        }
                    }
                }
            }
        }

        Defaults[.starkfinOpenStraightInto] = OpenStraightIntoRules.setting(
            profileID: user.id,
            type: type,
            householdMainID: user.starkfinHouseholdMainID
        )
    }

    /// Turning it off asks for nothing: it only puts Who's Watching back.
    static func turnOff() {
        Defaults[.starkfinOpenStraightInto] = nil
    }
}
