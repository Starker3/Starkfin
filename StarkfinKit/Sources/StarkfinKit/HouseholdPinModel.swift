//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// MARK: - The switch to open a household main with its PIN (owner, 15 Nov)

/// A household main's switch on this TV, "Ask for household PIN to open this account", and whether the Yes/No
/// question about it has been asked here. Stored per account, per device; never sent to the server, and never
/// Homestead's `RequiresPin`.
public struct OpenPinSwitch: Equatable, Sendable {

    /// `nil`: never stored, so the account was on this TV before the update (`HouseholdOpenPinRules.migrated`).
    public var isOn: Bool?
    public var questionAsked: Bool

    public init(isOn: Bool?, questionAsked: Bool) {
        self.isOn = isOn
        self.questionAsked = questionAsked
    }
}

/// What a password sign-in shows about the household PIN.
public enum SignInPinStep: Equatable, Sendable {

    /// An ordinary account, one that isn't a household yet, an administrator, or no answer from Homestead and no
    /// cached record: as today (the first profile on the TV is offered a PIN). A household main's question then
    /// waits for its next change to profiles.
    case asToday
    /// A household main: the Yes/No question, with no offer to set a PIN.
    case question(householdHasPin: Bool)
    /// A household main that was asked before, or wasn't signed in just now: nothing, and no offer to set a PIN.
    case nothing
}

/// Where the question is asked.
public enum OpenQuestionContext: Equatable, Sendable {

    case signIn
    /// Before a change to profiles or another protected change, which asks for the PIN itself next.
    case beforeChange
}

/// What follows the answer.
public enum OpenQuestionFollowUp: Equatable, Sendable {

    case turnOff
    case turnOn
    /// The household PIN on the server's keyboard; a match is stored on this TV and turns the switch on.
    /// Cancel, a wrong PIN or no answer leave it off.
    case askPinThenTurnOn
    /// The household has no PIN yet (data from before this change): set one first, Homestead first.
    case setPinThenTurnOn
}

/// What comes before a change that needs the household PIN.
public struct BeforeChangeSteps: Equatable, Sendable {

    /// No household PIN yet: one is set first (Homestead first), and the change goes on with it.
    public var setsHouseholdPin: Bool
    /// The Yes/No question, once per account on this TV.
    public var asksQuestion: Bool

    public init(setsHouseholdPin: Bool, asksQuestion: Bool) {
        self.setsHouseholdPin = setsHouseholdPin
        self.asksQuestion = asksQuestion
    }
}

/// A household main's PIN (owner, 15 Nov):
/// - the household PIN is required, and approves every change to profiles and the other protected changes;
/// - opening the main account to watch asks for it only with this TV's switch on (off by default);
/// - ordinary accounts are as before (owner rule 1), apart from the lock badge.
public enum HouseholdOpenPinRules {

    // MARK: Opening

    /// Whether opening the account on Who's Watching asks for a PIN, which is when its lock badge shows. A
    /// household main: its switch is on and it has a household PIN this TV can ask for
    /// (`HouseholdMainPinRules.asksOwnPin`). Any other account: its PIN on this TV, as the upstream check asks.
    public static func asksPinOnOpen(
        record: HouseholdRecord?,
        isAdministrator: Bool,
        isHouseholdProfile: Bool,
        hasLocalPin: Bool,
        switchOn: Bool
    ) -> Bool {
        guard let hasPin = HouseholdMainPinRules.asksOwnPin(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile,
            hasLocalPin: hasLocalPin
        ) else { return hasLocalPin }

        return switchOn && hasPin
    }

    /// A household main with its switch off opens without any PIN check, its PIN on this TV included.
    public static func opensWithoutPin(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool, switchOn: Bool) -> Bool {
        !switchOn && HouseholdMainPinRules.isHouseholdMain(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile
        )
    }

    /// Turning the switch off needs the household PIN; turning it on doesn't.
    public static func needsPinToTurn(on isOn: Bool) -> Bool {
        !isOn
    }

    // MARK: Default and migration

    /// A new password sign-in: off, and the question not asked yet.
    public static let atSignIn = OpenPinSwitch(isOn: false, questionAsked: false)

    /// An account never stored, so on this TV before the update.
    public static func needsMigration(_ value: OpenPinSwitch) -> Bool {
        value.isOn == nil
    }

    /// An account from before the update: one that asks for a PIN to open today keeps asking and isn't asked
    /// the question (the ruling: protection someone has isn't dropped). One that doesn't is off, and is asked
    /// at its next change to profiles. Never asked at launch.
    public static func migrated(asksToday: Bool) -> OpenPinSwitch {
        OpenPinSwitch(isOn: asksToday, questionAsked: asksToday)
    }

    /// The switch, going by what the account asks today until it's migrated.
    public static func isOn(_ value: OpenPinSwitch, asksToday: Bool) -> Bool {
        value.isOn ?? asksToday
    }

    /// An ordinary account setting or removing its own PIN: the switch follows, so an account that opens with
    /// its PIN keeps doing so if it becomes a household, and isn't asked the question then.
    public static func afterOrdinaryPinChange(_ value: OpenPinSwitch, hasPin: Bool) -> OpenPinSwitch {
        OpenPinSwitch(isOn: hasPin, questionAsked: hasPin)
    }

    // MARK: Sign-in

    /// After a password sign-in, once Homestead's list has answered (or not; no answer keeps the cached record).
    /// A household main is asked the question, once, only when it was signed in just now: an account from before
    /// the update is never asked at launch. Everyone else goes on as today.
    public static func signInStep(
        record: HouseholdRecord?,
        isAdministrator: Bool,
        isHouseholdProfile: Bool,
        questionAsked: Bool,
        signedInJustNow: Bool
    ) -> SignInPinStep {
        guard HouseholdMainPinRules.isHouseholdMain(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile
        ),
              let main = record?.main
        else { return .asToday }
        guard signedInJustNow, !questionAsked else { return .nothing }

        return .question(householdHasPin: main.hasPin)
    }

    /// What follows the question's answer.
    public static func afterAnswer(_ yes: Bool, householdHasPin: Bool, context: OpenQuestionContext) -> OpenQuestionFollowUp {
        guard yes else { return .turnOff }

        switch context {
        case .signIn:
            return householdHasPin ? .askPinThenTurnOn : .setPinThenTurnOn
        case .beforeChange:
            return .turnOn
        }
    }

    // MARK: A household needs a PIN

    /// Before a change that needs the household PIN: a household main (or an account adding its first
    /// household profile, `managesHousehold`) with no household PIN sets one first, here or on Homestead, and
    /// is asked the question once. Any other account is as today.
    public static func beforeChange(
        record: HouseholdRecord?,
        isAdministrator: Bool,
        isHouseholdProfile: Bool,
        hasLocalPin: Bool,
        questionAsked: Bool,
        managesHousehold: Bool
    ) -> BeforeChangeSteps {
        let isMain = HouseholdMainPinRules.isHouseholdMain(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile
        )
        let becomesMain = managesHousehold && !isAdministrator && !isHouseholdProfile && record?.canManage == true

        guard isMain || becomesMain else { return BeforeChangeSteps(setsHouseholdPin: false, asksQuestion: false) }

        return BeforeChangeSteps(
            setsHouseholdPin: !hasLocalPin && record?.main?.hasPin != true,
            asksQuestion: !questionAsked
        )
    }

    /// While a household has profiles, its PIN can't be removed (changing it is fine).
    public static func allowsRemovingPin(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> Bool {
        !namesHouseholdPin(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile)
    }

    /// A household main (its sign-in refused or not), whose PIN is called the household PIN wherever it's set,
    /// changed or asked for. Any other account keeps today's wording.
    public static func namesHouseholdPin(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> Bool {
        !isAdministrator && !isHouseholdProfile && record?.isHousehold == true
    }
}

// MARK: - One PIN, one value: Homestead first (owner, 15 Nov)

/// The PIN the user just confirmed before changing their own PIN, and where it was checked.
public enum ConfirmedMainPin: Equatable, Sendable {

    /// Matched by Homestead.
    case server(String)
    /// Checked against this TV's copy (offline, or an account that isn't checked on the server).
    case thisTV(String)
    /// Nothing was asked: there was no PIN to ask for.
    case notAsked
}

/// How Homestead answered a change to the household PIN.
public enum HouseholdPinChangeAnswer: Equatable, Sendable {

    case accepted
    case refused(status: Int, body: String?)
    case unreachable
}

/// A household main's PIN is changed on Homestead first, and on this TV only once Homestead has accepted it,
/// so the two never differ. Removing it is the same.
public enum HouseholdPinSyncRules {

    /// A household main whose sign-in isn't refused, not an administrator or a household profile (P5). Every
    /// other account changes its PIN on this TV only, as before.
    public static func changesHomesteadFirst(record: HouseholdRecord?, isAdministrator: Bool, isHouseholdProfile: Bool) -> Bool {
        HouseholdMainPinRules.isHouseholdMain(record: record, isAdministrator: isAdministrator, isHouseholdProfile: isHouseholdProfile)
    }

    /// `masterPin` for the change: the PIN just confirmed, when Homestead has one.
    public static func masterPin(confirmed: ConfirmedMainPin, serverHasPin: Bool) -> String? {
        guard serverHasPin else { return nil }

        switch confirmed {
        case let .server(pin), let .thisTV(pin): return pin
        case .notAsked: return nil
        }
    }

    /// After Homestead refused `masterPin`, "Enter your current household PIN to change it" is asked (once)
    /// only when the PIN confirmed wasn't Homestead's own match.
    public static func asksCurrentPinAfterRefusal(confirmed: ConfirmedMainPin) -> Bool {
        if case .server = confirmed {
            return false
        }
        return true
    }

    /// `nil` when it was accepted.
    public static func failureMessage(after answer: HouseholdPinChangeAnswer, mainName: String) -> String? {
        switch answer {
        case .accepted:
            nil
        case .unreachable:
            HouseholdCopy.householdPinNotChanged
        case let .refused(status, body):
            HouseholdFormRules.manageFailure(status: status, body: body, mainName: mainName)
        }
    }
}

// MARK: - A profile PIN that's the household PIN

public extension HouseholdPinRules {

    /// A profile's PIN may be the household PIN. Checked only against a household PIN this TV already knows.
    static func sharesHouseholdPin(profilePin: String?, householdPin: String?) -> Bool {
        guard let profilePin, let householdPin else { return false }

        return profilePin == householdPin
    }
}

// MARK: - Wording

public extension HouseholdCopy {

    static let householdPinTitle = "Household PIN"
    static let householdPinExplanation = "Approves changes to profiles, like adding a profile, age limits or unlocking a locked TV."
    static let setHouseholdPin = "Set household PIN"
    static let changeHouseholdPin = "Change household PIN"
    static let removeHouseholdPin = "Remove household PIN"
    static let newHouseholdPinPrompt = "Enter a 4-digit household PIN"
    static let currentHouseholdPinPrompt = "Enter your current household PIN to change it"
    static let householdPinRequired = "A household needs a PIN to approve changes to profiles."
    static let householdPinNotChanged = "Your household PIN wasn't changed. Try again when the server can be reached."

    static let openQuestionTitle = "Require household PIN to open this account on this Apple TV?"
    static let openQuestionMessage = "Changes to profiles always need the household PIN."
    static let openSwitchTitle = "Ask for household PIN to open this account"
    static let openSwitchFooter = "Off: anyone using this Apple TV can open your account to watch. Changes to profiles always need the PIN."
    /// The toast when Yes at sign-in didn't turn the switch on.
    static let openSwitchLater = "You can ask for the household PIN when opening this account in Settings > Security."

    static let mainPinNotFourDigits = "Your PIN on this Apple TV isn't 4 digits, so it can't be the household PIN. Change it to 4 digits first."

    /// Another profile's page, for a household main (fix round 1, I1).
    static func householdPinSetByMain(main: String) -> String {
        "\(main)'s household PIN is set from its own Settings."
    }

    static let profilePinNote = "Profile PIN: opens this profile only."
    static let sharedPinNote = "Anyone who knows this PIN can also approve changes to profiles."

    static func profilePinFooter(sharesHouseholdPin: Bool) -> String {
        sharesHouseholdPin ? "\(profilePinNote) \(sharedPinNote)" : profilePinNote
    }

    static func pinPrompt(name: String, household: Bool) -> String {
        household ? "Enter \(name)'s household PIN" : pinPrompt(name: name)
    }

    /// A prompt for a household main's own PIN, naming it the household PIN: the first "your PIN" or "X's PIN",
    /// the PIN being asked for, becomes "your household PIN" or "X's household PIN". Another profile's PIN later
    /// in the sentence is left alone (fix round 1).
    static func namingHouseholdPin(_ reason: String) -> String {
        guard !reason.contains("household PIN") else { return reason }

        let first = ["your PIN", "'s PIN"]
            .compactMap { reason.range(of: $0) }
            .min { $0.lowerBound < $1.lowerBound }
        guard let first else { return reason }

        return reason.replacingCharacters(in: first, with: reason[first].replacing("PIN", with: "household PIN"))
    }
}
