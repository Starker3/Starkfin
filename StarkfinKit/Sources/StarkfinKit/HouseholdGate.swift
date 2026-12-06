//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// MARK: - The household PIN gate (fix round 1, C1)

/// A change the signed-in profile makes to another profile, or to this TV's protections.
public enum ProfileChange: CaseIterable, Equatable, Sendable {

    case deleteProfile
    case makeFull
    case makeRestricted
    /// Setting or changing another profile's PIN.
    case setPin
    case resetPin
    case pinToLeaveOn
    case pinToLeaveOff
    /// A Lock PIN where there's none.
    case setLockPin
    case changeLockPin
    case removeLockPin
    case wrongPinLimitOn
    case wrongPinLimitOff
    /// Any other check of the signed-in profile's own PIN: turning a lock on, turning the open switch off.
    case otherProtectedChange
    /// The signed-in profile signs out of this TV (owner TV test 16 Nov). Only a household main is asked, for
    /// its household PIN, and only when it has one: leaving never sets a PIN first.
    case signOut
    /// The last Full profile signs out and takes the other profiles with it (fix round 2, R1). Every profile is
    /// asked for the PIN Delete would ask for, but a household main is never made to set a household PIN: with
    /// none, only its own PIN on this TV is asked, if it has one.
    case signOutTakingOthers
    /// Approving a Quick Connect code, which signs this account in on another device (NER-1043). Only a household
    /// main is asked: its profiles can't approve (Homestead refuses), but a child using a device opened as the
    /// main could.
    case approveQuickConnect
}

/// A failure the app shows as a message.
public struct HouseholdPinFailure: Error, Equatable, Sendable {

    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

/// What the gate does once the server has (or hasn't) checked a household main's PIN.
public enum HouseholdGateDecision: Equatable, Sendable {

    case allow
    /// The server couldn't check it: this TV's copy decides, as before.
    case checkThisTV
    /// Nothing could check it: the change doesn't happen.
    case refuse
}

/// One gate before every change to another profile (owner, 15 Nov; fix round 1, C1). A household main opens
/// without its PIN when its switch is off, so nothing may rely on "the main was opened with its PIN": every
/// change asks for the household PIN, whatever the switch says. An ordinary Full profile is asked as before.
public enum HouseholdGateRules {

    /// Whether `change` asks the signed-in profile for its PIN first.
    /// - A household main: every change, except those that only add protection and have their own check
    ///   (PIN to leave on runs the lock's turn-on check; the wrong-PIN limit on needs nothing).
    /// - Any other profile: as before (deleting, making Full, changing or removing the Lock PIN, and turning the
    ///   wrong-PIN limit off). Signing out asks only a household main (owner TV test 16 Nov): an ordinary
    ///   profile leaves as Switch user does.
    public static func needsManagerPin(_ change: ProfileChange, managerIsHouseholdMain: Bool) -> Bool {
        switch change {
        case .pinToLeaveOn, .wrongPinLimitOn:
            false
        case .deleteProfile, .makeFull, .changeLockPin, .removeLockPin, .wrongPinLimitOff, .otherProtectedChange,
             .signOutTakingOthers:
            true
        case .makeRestricted, .setPin, .resetPin, .pinToLeaveOff, .setLockPin, .signOut, .approveQuickConnect:
            managerIsHouseholdMain
        }
    }

    /// After the server-first check of a household main's PIN (`nil`: it can't be checked on the server, as
    /// with a refused sign-in or LAN bypass). It fails closed unless this TV has a copy, or the server itself
    /// skips the PIN on the local network (an administrator's choice, F8).
    public static func afterServerCheck(_ confirmed: ConfirmedMainPin?, hasLocalPin: Bool, serverSkipsPin: Bool) -> HouseholdGateDecision {
        switch confirmed {
        case .server?, .thisTV?:
            .allow
        case .notAsked?:
            serverSkipsPin ? .allow : .refuse
        case nil:
            hasLocalPin ? .checkThisTV : (serverSkipsPin ? .allow : .refuse)
        }
    }

    /// The gate, in order. A household main: a missing household PIN is set first (which then stands for the
    /// change), then its PIN is checked on the server, then per `afterServerCheck`. Any other profile: its own
    /// check, when the change needs one. Throws `HouseholdPinFailure` when nothing could check the PIN.
    /// Signing out never sets a missing PIN: a household main with none (`householdHasPin` false) isn't asked for
    /// a household PIN (`.signOutTakingOthers` still checks its own PIN on this TV, if it has one).
    public static func confirm(
        isolation: isolated (any Actor)? = #isolation,
        _ change: ProfileChange,
        managerIsHouseholdMain: Bool,
        hasLocalPin: Bool,
        serverSkipsPin: Bool,
        householdHasPin: Bool = true,
        prepare: () async throws -> String?,
        checkOnServer: () async throws -> ConfirmedMainPin?,
        checkThisTV: () async throws -> Void,
        checkOrdinary: () async throws -> Void
    ) async throws {
        guard needsManagerPin(change, managerIsHouseholdMain: managerIsHouseholdMain) else { return }
        guard managerIsHouseholdMain else {
            try await checkOrdinary()
            return
        }

        switch change {
        case .signOut:
            guard householdHasPin else { return }

        case .signOutTakingOthers:
            // Never sets a PIN first (owner: signing out never forces one); its own PIN on this TV, if any.
            guard householdHasPin else {
                if hasLocalPin {
                    try await checkThisTV()
                }
                return
            }

        default:
            if try await prepare() != nil {
                return
            }
        }

        switch try await afterServerCheck(checkOnServer(), hasLocalPin: hasLocalPin, serverSkipsPin: serverSkipsPin) {
        case .allow:
            return
        case .checkThisTV:
            try await checkThisTV()
        case .refuse:
            throw HouseholdPinFailure(HouseholdCopy.serverPinUnchecked)
        }
    }

    /// Another profile's page: a household main's PIN is its household PIN, set only from its own Settings and
    /// on Homestead first (fix round 1, I1), so its page offers nothing. Any other profile as before.
    public static func managedPinActions(type: ProfileType?, hasPin: Bool, targetIsHouseholdMain: Bool) -> [ManagedPinAction] {
        targetIsHouseholdMain ? [] : ProfileTypeRules.managedPinActions(type: type, hasPin: hasPin)
    }
}

// MARK: - Changing the household PIN, in order (fix round 1, M1, M6)

/// How a profile's own PIN change goes.
public enum HouseholdPinChangeRoute: Equatable, Sendable {

    /// A household main: Homestead first, then this TV.
    case homesteadFirst
    /// Any other account: this TV only, as before.
    case thisTVOnly
    /// A household main that can't reach Homestead with its sign-in (refused): nothing changes.
    case refuse
}

public extension HouseholdPinSyncRules {

    static func route(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> HouseholdPinChangeRoute {
        if changesHomesteadFirst(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile) {
            return .homesteadFirst
        }
        if HouseholdOpenPinRules.namesHouseholdPin(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile
        ) {
            return .refuse
        }
        return .thisTVOnly
    }

    /// The change, in order: `send` (with `masterPin` `nil` meaning the PIN just confirmed) goes to Homestead;
    /// a 400 asks for the current household PIN once, when the PIN confirmed wasn't Homestead's own match, and
    /// sends again; `applyOnThisTV` runs only once Homestead has accepted. Throws `HouseholdPinFailure`, with
    /// nothing changed, otherwise.
    static func perform(
        isolation: isolated (any Actor)? = #isolation,
        route: HouseholdPinChangeRoute,
        confirmed: ConfirmedMainPin,
        mainName: String,
        send: (_ currentPin: String?) async throws -> HouseholdPinChangeAnswer,
        askCurrentPin: () async throws -> String,
        applyOnThisTV: () throws -> Void
    ) async throws {
        switch route {
        case .thisTVOnly:
            try applyOnThisTV()
            return

        case .refuse:
            throw HouseholdPinFailure("\(HouseholdCopy.signInAgainFirst(main: mainName)). \(HouseholdCopy.householdPinNotChanged)")

        case .homesteadFirst:
            break
        }

        var answer = try await send(nil)

        if case .refused(status: 400, _) = answer, asksCurrentPinAfterRefusal(confirmed: confirmed) {
            answer = try await send(askCurrentPin())
        }

        if let message = failureMessage(after: answer, mainName: mainName) {
            throw HouseholdPinFailure(message)
        }

        try applyOnThisTV()
    }
}

// MARK: - The first household profile (fix round 1, I2)

/// The household PIN before the first household profile: it's on Homestead before the profile is created.
public enum FirstProfilePinStep: Equatable, Sendable {

    /// Already a household, or not a main: as before.
    case asBefore
    /// No PIN anywhere: one is set first (Homestead first).
    case setHouseholdPin
    /// Homestead has one (set on the web): asked for on the household keyboard and checked there.
    case askServerPin
    /// Only this TV has one: it's confirmed here, then sent to Homestead before the profile is created.
    case sendThisTVPinFirst
}

public extension HouseholdOpenPinRules {

    static func firstProfilePinStep(
        record: HouseholdRecord?,
        isAdministrator: Bool,
        isHouseholdProfile: Bool,
        hasLocalPin: Bool
    ) -> FirstProfilePinStep {
        guard !isAdministrator,
              !isHouseholdProfile,
              let record,
              record.canManage,
              !record.isHousehold,
              let main = record.main
        else { return .asBefore }

        if main.hasPin {
            return .askServerPin
        }
        return hasLocalPin ? .sendThisTVPinFirst : .setHouseholdPin
    }

    // MARK: A PIN chosen while signing in (fix round 1, I3)

    /// A new sign-in. A PIN chosen on the sign-in screen opens the account, as an ordinary account's own PIN
    /// does, so the switch follows it.
    static func atSignIn(pinChosen: Bool) -> OpenPinSwitch {
        pinChosen ? afterOrdinaryPinChange(atSignIn, hasPin: true) : atSignIn
    }

    /// Once the account turns out to be a household main, a PIN chosen while signing in that the server never
    /// matched is dropped: the household PIN is the only PIN, and the question decides opening.
    static func dropsSignInPin(isHouseholdMain: Bool, pinChosenAtSignIn: Bool) -> Bool {
        isHouseholdMain && pinChosenAtSignIn
    }
}
