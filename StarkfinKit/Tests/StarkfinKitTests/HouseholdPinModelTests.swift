//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// The household PIN and the switch to open the main account with it (owner, 15 Nov, three follow-ups).
struct HouseholdPinModelTests {

    private let main = HouseholdFixtures.mainID

    /// The staging household: the main has a PIN, and three profiles.
    private func household() throws -> HouseholdRecord {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        return try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))
    }

    private func withoutServerPin(_ record: HouseholdRecord) -> HouseholdRecord {
        var record = record
        record.main?.hasPin = false
        record.main?.requiresPin = false
        return record
    }

    /// Homestead is there and the account is a main, but it has no profiles yet.
    private func notYetHousehold(serverPin: Bool = false) throws -> HouseholdRecord {
        var record = try household()
        record.profiles = []
        record.main?.hasPin = serverPin
        record.main?.requiresPin = serverPin
        return record
    }

    private func rows() throws -> HouseholdListOutcome {
        try .rows(HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list))
    }

    // MARK: - Opening the main account (the switch)

    private func opens(
        _ record: HouseholdRecord?,
        local: Bool = false,
        switchOn: Bool,
        isAdministrator: Bool = false,
        isHouseholdProfile: Bool = false
    ) -> Bool {
        HouseholdOpenPinRules.asksPinOnOpen(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile,
            hasLocalPin: local,
            switchOn: switchOn
        )
    }

    @Test
    func `a household main with the switch off opens without a PIN, whatever PIN it has`() throws {
        #expect(try !opens(household(), switchOn: false))
        #expect(try !opens(household(), local: true, switchOn: false))
        #expect(try HouseholdOpenPinRules.opensWithoutPin(
            record: household(),
            isAdministrator: false,
            isHouseholdProfile: false,
            switchOn: false
        ))
    }

    @Test
    func `a household main with the switch on asks for its household PIN, from the server or this TV`() throws {
        #expect(try opens(household(), switchOn: true))
        #expect(try opens(household(), local: true, switchOn: true))
        #expect(try opens(withoutServerPin(household()), local: true, switchOn: true))
        #expect(try !HouseholdOpenPinRules.opensWithoutPin(
            record: household(),
            isAdministrator: false,
            isHouseholdProfile: false,
            switchOn: true
        ))
    }

    @Test
    func `a household main with the switch on but no PIN anywhere has nothing to ask`() throws {
        #expect(try !opens(withoutServerPin(household()), switchOn: true))
    }

    @Test
    func `the switch skips the server PIN on the local network as Part C does, unless this TV has a copy`() throws {
        var record = try household()
        record.main?.bypassPinOnLocalNetwork = true

        #expect(!opens(record, switchOn: true))
        #expect(opens(record, local: true, switchOn: true))
    }

    @Test
    func `an ordinary account asks whenever its PIN on this TV is asked for, whatever the switch says`() throws {
        // The owner's request: ordinary PIN profiles get the badge too. Their behaviour is unchanged.
        #expect(opens(nil, local: true, switchOn: false))
        #expect(!opens(nil, local: false, switchOn: true))
        #expect(try opens(notYetHousehold(), local: true, switchOn: false))
        #expect(try opens(household(), local: true, switchOn: false, isAdministrator: true))
        #expect(try !HouseholdOpenPinRules.opensWithoutPin(record: nil, isAdministrator: false, isHouseholdProfile: false, switchOn: false))
        #expect(try !HouseholdOpenPinRules.opensWithoutPin(
            record: notYetHousehold(),
            isAdministrator: false,
            isHouseholdProfile: false,
            switchOn: false
        ))
    }

    @Test
    func `a household main whose sign-in is refused is checked on this TV as before`() throws {
        var refused = try household()
        refused.mainSignInRefused = true

        #expect(opens(refused, local: true, switchOn: false))
        #expect(!HouseholdOpenPinRules.opensWithoutPin(record: refused, isAdministrator: false, isHouseholdProfile: false, switchOn: false))
    }

    @Test
    func `turning the switch off needs the household PIN, turning it on doesn't`() {
        #expect(HouseholdOpenPinRules.needsPinToTurn(on: false))
        #expect(!HouseholdOpenPinRules.needsPinToTurn(on: true))
    }

    // MARK: - The switch's default and migration

    @Test
    func `a new sign-in starts with the switch off and the question not asked`() {
        #expect(HouseholdOpenPinRules.atSignIn == OpenPinSwitch(isOn: false, questionAsked: false))
    }

    @Test
    func `an account from before the update that asks for a PIN to open keeps asking, and isn't asked the question`() {
        #expect(HouseholdOpenPinRules.migrated(asksToday: true) == OpenPinSwitch(isOn: true, questionAsked: true))
    }

    @Test
    func `an account from before the update without a PIN has the switch off, and is asked the question later`() {
        #expect(HouseholdOpenPinRules.migrated(asksToday: false) == OpenPinSwitch(isOn: false, questionAsked: false))
    }

    @Test
    func `only an account never stored is migrated`() {
        #expect(HouseholdOpenPinRules.needsMigration(OpenPinSwitch(isOn: nil, questionAsked: false)))
        #expect(!HouseholdOpenPinRules.needsMigration(OpenPinSwitch(isOn: false, questionAsked: false)))
        #expect(!HouseholdOpenPinRules.needsMigration(OpenPinSwitch(isOn: true, questionAsked: true)))
    }

    @Test
    func `an unmigrated switch goes by whether the account asks today`() {
        #expect(HouseholdOpenPinRules.isOn(OpenPinSwitch(isOn: nil, questionAsked: false), asksToday: true))
        #expect(!HouseholdOpenPinRules.isOn(OpenPinSwitch(isOn: nil, questionAsked: false), asksToday: false))
        #expect(!HouseholdOpenPinRules.isOn(OpenPinSwitch(isOn: false, questionAsked: true), asksToday: true))
        #expect(HouseholdOpenPinRules.isOn(OpenPinSwitch(isOn: true, questionAsked: true), asksToday: false))
    }

    @Test
    func `an ordinary account's own PIN keeps the switch in step, so a PIN it relies on isn't dropped when it becomes a household`() {
        let off = OpenPinSwitch(isOn: false, questionAsked: false)

        #expect(HouseholdOpenPinRules.afterOrdinaryPinChange(off, hasPin: true) == OpenPinSwitch(isOn: true, questionAsked: true))
        #expect(HouseholdOpenPinRules.afterOrdinaryPinChange(
            OpenPinSwitch(isOn: true, questionAsked: true),
            hasPin: false
        ) == OpenPinSwitch(isOn: false, questionAsked: false))
    }

    // MARK: - Sign-in

    private func signIn(
        _ record: HouseholdRecord?,
        isAdministrator: Bool = false,
        isHouseholdProfile: Bool = false,
        questionAsked: Bool = false,
        signedInJustNow: Bool = true
    ) -> SignInPinStep {
        HouseholdOpenPinRules.signInStep(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: isHouseholdProfile,
            questionAsked: questionAsked,
            signedInJustNow: signedInJustNow
        )
    }

    @Test
    func `a new household main with a household PIN is asked the question, and gets no offer to set a PIN`() throws {
        #expect(try signIn(household()) == .question(householdHasPin: true))
    }

    @Test
    func `a new household main with a server PIN skipped on the local network still has a household PIN`() throws {
        var record = try household()
        record.main?.bypassPinOnLocalNetwork = true

        #expect(signIn(record) == .question(householdHasPin: true))
    }

    @Test
    func `a new household main without a household PIN, from before this change, is asked the question too`() throws {
        #expect(try signIn(withoutServerPin(household())) == .question(householdHasPin: false))
    }

    @Test
    func `a household main that was asked before isn't asked again, and isn't offered a PIN`() throws {
        #expect(try signIn(household(), questionAsked: true) == .nothing)
    }

    @Test
    func `a household main from before the update that's still marked new isn't asked at launch`() throws {
        #expect(try signIn(household(), signedInJustNow: false) == .nothing)
    }

    @Test
    func `an ordinary account, an account that isn't a household yet, an administrator or a household profile signs in as today`() throws {
        #expect(signIn(HouseholdRecord(homestead: .absent, main: nil, profiles: [])) == .asToday)
        #expect(try signIn(notYetHousehold()) == .asToday)
        #expect(try signIn(notYetHousehold(serverPin: true)) == .asToday)
        #expect(try signIn(household(), isAdministrator: true) == .asToday)
        #expect(try signIn(household(), isHouseholdProfile: true) == .asToday)
        #expect(signIn(nil) == .asToday)
    }

    @Test
    func `with no answer and no record the sign-in goes on as today; a cached household is still a household`() throws {
        // No answer leaves the cached record as it was (`HouseholdRules.record(after:)`).
        #expect(signIn(nil) == .asToday)
        #expect(try signIn(HouseholdRules.record(after: .unreachable, accountID: main, previous: household())) ==
            .question(householdHasPin: true))
    }

    @Test
    func `Yes at sign-in asks for the household PIN, or sets one first; No turns the switch off`() {
        #expect(HouseholdOpenPinRules.afterAnswer(true, householdHasPin: true, context: .signIn) == .askPinThenTurnOn)
        #expect(HouseholdOpenPinRules.afterAnswer(true, householdHasPin: false, context: .signIn) == .setPinThenTurnOn)
        #expect(HouseholdOpenPinRules.afterAnswer(false, householdHasPin: true, context: .signIn) == .turnOff)
        #expect(HouseholdOpenPinRules.afterAnswer(false, householdHasPin: false, context: .signIn) == .turnOff)
    }

    @Test
    func `Yes before a change to profiles turns the switch on: the change itself asks for the PIN next`() {
        #expect(HouseholdOpenPinRules.afterAnswer(true, householdHasPin: true, context: .beforeChange) == .turnOn)
        #expect(HouseholdOpenPinRules.afterAnswer(false, householdHasPin: true, context: .beforeChange) == .turnOff)
    }

    // MARK: - A household needs a PIN

    private func before(
        _ record: HouseholdRecord?,
        local: Bool = false,
        questionAsked: Bool = false,
        firstProfile: Bool = false,
        isAdministrator: Bool = false
    ) -> BeforeChangeSteps {
        HouseholdOpenPinRules.beforeChange(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: false,
            hasLocalPin: local,
            questionAsked: questionAsked,
            managesHousehold: firstProfile
        )
    }

    @Test
    func `the first profile on an account with no household PIN sets one, then asks the question, then goes on`() throws {
        #expect(try before(notYetHousehold(), firstProfile: true) == BeforeChangeSteps(setsHouseholdPin: true, asksQuestion: true))
    }

    @Test
    func `the first profile with a household PIN already only asks the question`() throws {
        #expect(try before(notYetHousehold(serverPin: true), firstProfile: true) == BeforeChangeSteps(
            setsHouseholdPin: false,
            asksQuestion: true
        ))
        #expect(try before(notYetHousehold(), local: true, firstProfile: true) == BeforeChangeSteps(
            setsHouseholdPin: false,
            asksQuestion: true
        ))
    }

    @Test
    func `an existing main without a PIN sets one at its next change, then is asked once`() throws {
        let record = try withoutServerPin(household())

        #expect(before(record) == BeforeChangeSteps(setsHouseholdPin: true, asksQuestion: true))
        #expect(before(record, questionAsked: true) == BeforeChangeSteps(setsHouseholdPin: true, asksQuestion: false))
    }

    @Test
    func `an existing main with a PIN that was asked, or migrated asking, goes straight on`() throws {
        #expect(try before(household(), questionAsked: true) == BeforeChangeSteps(setsHouseholdPin: false, asksQuestion: false))
    }

    @Test
    func `an ordinary account's sensitive change is as today`() throws {
        #expect(before(nil, local: false) == BeforeChangeSteps(setsHouseholdPin: false, asksQuestion: false))
        // Not a household yet, and not adding its first profile: rule 1.
        #expect(try before(notYetHousehold()) == BeforeChangeSteps(setsHouseholdPin: false, asksQuestion: false))
        #expect(try before(household(), isAdministrator: true) == BeforeChangeSteps(setsHouseholdPin: false, asksQuestion: false))
    }

    @Test
    func `a household's PIN can't be removed while it has profiles; changing it is fine`() throws {
        #expect(try !HouseholdOpenPinRules.allowsRemovingPin(record: household(), isAdministrator: false, isHouseholdProfile: false))

        var refused = try household()
        refused.mainSignInRefused = true
        #expect(!HouseholdOpenPinRules.allowsRemovingPin(record: refused, isAdministrator: false, isHouseholdProfile: false))

        #expect(try HouseholdOpenPinRules.allowsRemovingPin(
            record: notYetHousehold(serverPin: true),
            isAdministrator: false,
            isHouseholdProfile: false
        ))
        #expect(HouseholdOpenPinRules.allowsRemovingPin(record: nil, isAdministrator: false, isHouseholdProfile: false))
        #expect(try HouseholdOpenPinRules.allowsRemovingPin(record: household(), isAdministrator: true, isHouseholdProfile: false))
    }

    @Test
    func `the household PIN is named for a household main only`() throws {
        #expect(try HouseholdOpenPinRules.namesHouseholdPin(record: household(), isAdministrator: false, isHouseholdProfile: false))

        var refused = try household()
        refused.mainSignInRefused = true
        #expect(HouseholdOpenPinRules.namesHouseholdPin(record: refused, isAdministrator: false, isHouseholdProfile: false))

        #expect(try !HouseholdOpenPinRules.namesHouseholdPin(record: notYetHousehold(), isAdministrator: false, isHouseholdProfile: false))
        #expect(!HouseholdOpenPinRules.namesHouseholdPin(record: nil, isAdministrator: false, isHouseholdProfile: false))
        #expect(try !HouseholdOpenPinRules.namesHouseholdPin(record: household(), isAdministrator: true, isHouseholdProfile: false))
        #expect(try !HouseholdOpenPinRules.namesHouseholdPin(record: household(), isAdministrator: false, isHouseholdProfile: true))
    }

    // MARK: - One PIN, one value: Homestead first

    @Test
    func `a household main's PIN changes on Homestead first`() throws {
        #expect(try HouseholdPinSyncRules.changesHomesteadFirst(record: household(), isAdministrator: false, isHouseholdProfile: false))
        #expect(try HouseholdPinSyncRules.changesHomesteadFirst(
            record: withoutServerPin(household()),
            isAdministrator: false,
            isHouseholdProfile: false
        ))
    }

    @Test
    func `any other account's PIN changes on this TV only, as before`() throws {
        var refused = try household()
        refused.mainSignInRefused = true

        #expect(!HouseholdPinSyncRules.changesHomesteadFirst(record: refused, isAdministrator: false, isHouseholdProfile: false))
        #expect(try !HouseholdPinSyncRules.changesHomesteadFirst(
            record: notYetHousehold(),
            isAdministrator: false,
            isHouseholdProfile: false
        ))
        #expect(!HouseholdPinSyncRules.changesHomesteadFirst(record: nil, isAdministrator: false, isHouseholdProfile: false))
        #expect(try !HouseholdPinSyncRules.changesHomesteadFirst(record: household(), isAdministrator: true, isHouseholdProfile: false))
        #expect(try !HouseholdPinSyncRules.changesHomesteadFirst(record: household(), isAdministrator: false, isHouseholdProfile: true))
    }

    @Test
    func `the master PIN sent is the PIN just confirmed, when Homestead has one`() {
        #expect(HouseholdPinSyncRules.masterPin(confirmed: .server("1357"), serverHasPin: true) == "1357")
        #expect(HouseholdPinSyncRules.masterPin(confirmed: .thisTV("2468"), serverHasPin: true) == "2468")
        #expect(HouseholdPinSyncRules.masterPin(confirmed: .notAsked, serverHasPin: true) == nil)
        #expect(HouseholdPinSyncRules.masterPin(confirmed: .server("1357"), serverHasPin: false) == nil)
    }

    @Test
    func `the current household PIN is asked for only when the PIN confirmed wasn't the server's`() {
        #expect(!HouseholdPinSyncRules.asksCurrentPinAfterRefusal(confirmed: .server("1357")))
        #expect(HouseholdPinSyncRules.asksCurrentPinAfterRefusal(confirmed: .thisTV("2468")))
        #expect(HouseholdPinSyncRules.asksCurrentPinAfterRefusal(confirmed: .notAsked))
    }

    @Test
    func `a change that didn't reach Homestead says nothing changed; a refusal gives its own reason`() {
        #expect(HouseholdPinSyncRules.failureMessage(after: .unreachable, mainName: "Family") == HouseholdCopy.householdPinNotChanged)
        #expect(HouseholdPinSyncRules.failureMessage(
            after: .refused(status: 400, body: "Invalid master PIN"),
            mainName: "Family"
        ) == "That isn't Family's household PIN.")
        #expect(HouseholdPinSyncRules.failureMessage(after: .refused(status: 429, body: nil), mainName: "Family") == HouseholdCopy
            .tooManyPins)
        #expect(HouseholdPinSyncRules.failureMessage(after: .accepted, mainName: "Family") == nil)
    }

    // MARK: - The same PIN for a profile

    @Test
    func `a profile PIN may be the household PIN, and the form says so once`() {
        #expect(HouseholdPinRules.sharesHouseholdPin(profilePin: "1357", householdPin: "1357"))
        #expect(!HouseholdPinRules.sharesHouseholdPin(profilePin: "1357", householdPin: "2468"))
        #expect(!HouseholdPinRules.sharesHouseholdPin(profilePin: "1357", householdPin: nil))
        #expect(!HouseholdPinRules.sharesHouseholdPin(profilePin: nil, householdPin: "1357"))

        #expect(HouseholdCopy.profilePinFooter(sharesHouseholdPin: false) == "Profile PIN: opens this profile only.")
        #expect(HouseholdCopy.profilePinFooter(sharesHouseholdPin: true)
            == "Profile PIN: opens this profile only. Anyone who knows this PIN can also approve changes to profiles.")
    }

    // MARK: - Wording

    @Test
    func `the copy is word for word`() {
        #expect(HouseholdCopy.householdPinTitle == "Household PIN")
        #expect(HouseholdCopy
            .householdPinExplanation == "Approves changes to profiles, like adding a profile, age limits or unlocking a locked TV.")
        #expect(HouseholdCopy.openQuestionTitle == "Require household PIN to open this account on this Apple TV?")
        #expect(HouseholdCopy.openQuestionMessage == "Changes to profiles always need the household PIN.")
        #expect(HouseholdCopy.openSwitchTitle == "Ask for household PIN to open this account")
        #expect(HouseholdCopy
            .openSwitchFooter == "Off: anyone using this Apple TV can open your account to watch. Changes to profiles always need the PIN.")
        #expect(HouseholdCopy.householdPinRequired == "A household needs a PIN to approve changes to profiles.")
        #expect(HouseholdCopy.householdPinNotChanged == "Your household PIN wasn't changed. Try again when the server can be reached.")
        #expect(HouseholdCopy.currentHouseholdPinPrompt == "Enter your current household PIN to change it")
        #expect(HouseholdCopy.householdPinSetByMain(main: "Family") == "Family's household PIN is set from its own Settings.")
        #expect(HouseholdCopy.mainPinNotFourDigits
            == "Your PIN on this Apple TV isn't 4 digits, so it can't be the household PIN. Change it to 4 digits first.")
    }

    @Test
    func `a household main's PIN prompts name the household PIN`() {
        #expect(HouseholdCopy.namingHouseholdPin("Enter your PIN to stop limiting wrong PINs")
            == "Enter your household PIN to stop limiting wrong PINs")
        #expect(HouseholdCopy.namingHouseholdPin("Enter Family's PIN to approve a Full profile")
            == "Enter Family's household PIN to approve a Full profile")
        #expect(HouseholdCopy.namingHouseholdPin("Enter your household PIN to change it") == "Enter your household PIN to change it")
        // Only the PIN asked for is renamed, not another profile's PIN in the same sentence (fix round 1 QA).
        #expect(HouseholdCopy.namingHouseholdPin("Enter your PIN to set Ruby's PIN")
            == "Enter your household PIN to set Ruby's PIN")
        #expect(HouseholdCopy.pinPrompt(name: "Family", household: true) == "Enter Family's household PIN")
        #expect(HouseholdCopy.pinPrompt(name: "Family", household: false) == "Enter Family's PIN")
        #expect(HouseholdCopy.mainPinToAdd(main: "Family") == "Enter Family's household PIN to add a profile")
        #expect(HouseholdCopy.mainPinToChange(main: "Family") == "Enter Family's household PIN to change household profiles")
        #expect(HouseholdCopy.wrongMainPin(main: "Family") == "That isn't Family's household PIN.")
    }
}
