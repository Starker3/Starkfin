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

struct HouseholdRulesTests {

    private let main = HouseholdFixtures.mainID

    private func stagingRows() throws -> [HomesteadProfileRow] {
        try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
    }

    // MARK: - The record after a list call (spec 3)

    @Test
    func `a list with profiles makes a household`() throws {
        let record = try #require(HouseholdRules.record(after: .rows(stagingRows()), accountID: main, previous: nil))

        #expect(record.homestead == .present)
        #expect(!record.mainSignInRefused)
        #expect(record.main?.name == "Family")
        #expect(record.main?.hasPin == true)
        #expect(record.profiles.map(\.name) == ["Kids", "Teen", "Tween"])
        #expect(record.profiles.map(\.requiresPin) == [true, false, true])
        #expect(record.profiles[2].allLibraries == false)
        #expect(record.profiles[2].enabledFolders == [HouseholdFixtures.moviesID])
        #expect(record.isHousehold)
        #expect(record.canManage)
    }

    @Test
    func `a list with only the main account can become a household`() throws {
        let rows = try stagingRows().filter(\.isMaster)
        let record = try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))

        #expect(record.canManage)
        #expect(!record.isHousehold)
    }

    @Test
    func `ids match with or without dashes and in any case`() throws {
        let dashed = "11111111-1111-1111-1111-111111111111"
        let record = try #require(HouseholdRules.record(after: .rows(stagingRows()), accountID: dashed, previous: nil))

        #expect(record.isHousehold)
        #expect(HouseholdRules.sameID("AB-cd", "abCD"))
        #expect(!HouseholdRules.sameID("ab", "abc"))
    }

    @Test
    func `an administrator main is never a household`() throws {
        var rows = try stagingRows()
        rows[0].isAdministrator = true
        let record = try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))

        #expect(record.main == nil)
        #expect(record.profiles.isEmpty)
        #expect(!record.isHousehold)
        #expect(!record.canManage)
    }

    @Test
    func `a hyphenated id matches a hyphen-less one both ways`() {
        #expect(HouseholdRules.sameID("11111111-1111-1111-1111-111111111111", "11111111111111111111111111111111"))
        #expect(HouseholdRules.sameID("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", "aaaaaaaabbbbccccddddeeeeeeeeeeee"))
    }

    @Test
    func `another account's list is never this account's household`() throws {
        let record = try #require(HouseholdRules.record(after: .rows(stagingRows()), accountID: HouseholdFixtures.kidsID, previous: nil))

        #expect(record.main == nil)
        #expect(record.profiles.isEmpty)
        #expect(!record.canManage)
    }

    @Test
    func `rows that can't be opened or belong elsewhere are left out`() throws {
        var rows = try stagingRows()
        rows[1].canOpen = false
        rows[2].masterUserId = "99999999999999999999999999999999"
        let record = try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))

        #expect(record.profiles.map(\.name) == ["Tween"])
    }

    @Test
    func `a 404 means no Homestead and hides the household`() throws {
        let previous = try HouseholdRules.record(after: .rows(stagingRows()), accountID: main, previous: nil)
        let record = try #require(HouseholdRules.record(after: .status(404), accountID: main, previous: previous))

        #expect(record.homestead == .absent)
        #expect(!record.isHousehold)
        #expect(!record.canManage)
        // Kept, so the household comes back as it was if Homestead does.
        #expect(record.profiles.count == 3)

        let first = try #require(HouseholdRules.record(after: .status(404), accountID: main, previous: nil))
        #expect(first.homestead == .absent)
    }

    @Test
    func `a 401 marks the main sign-in refused`() throws {
        let previous = try HouseholdRules.record(after: .rows(stagingRows()), accountID: main, previous: nil)
        let refused = try #require(HouseholdRules.record(after: .status(401), accountID: main, previous: previous))

        #expect(refused.mainSignInRefused)
        #expect(refused.needsSignInAgain)
        #expect(refused.profiles.count == 3)
        #expect(HouseholdRules.record(after: .status(401), accountID: main, previous: nil) == nil)

        // A fresh list clears it.
        let fresh = try #require(HouseholdRules.record(after: .rows(stagingRows()), accountID: main, previous: refused))
        #expect(!fresh.mainSignInRefused)
    }

    @Test
    func `other failures keep the cache as it was`() throws {
        let previous = try HouseholdRules.record(after: .rows(stagingRows()), accountID: main, previous: nil)

        #expect(HouseholdRules.record(after: .unreachable, accountID: main, previous: previous) == previous)
        #expect(HouseholdRules.record(after: .status(500), accountID: main, previous: previous) == previous)
        #expect(HouseholdRules.record(after: .status(403), accountID: main, previous: previous) == previous)
        #expect(HouseholdRules.record(after: .unreachable, accountID: main, previous: nil) == nil)
    }

    // MARK: - Opening (spec 4)

    @Test
    func `switch refusals map to the spec's messages`() {
        #expect(HouseholdRules.openFailure(status: 400, refusal: nil, body: "Invalid PIN code.", sentPin: true) == .wrongPin)
        #expect(HouseholdRules.openFailure(status: 400, refusal: nil, body: nil, sentPin: true) == .wrongPin)
        #expect(HouseholdRules.openFailure(
            status: 400,
            refusal: nil,
            body: "This profile has too many active sessions.",
            sentPin: true
        ) == .message("This profile has too many active sessions."))
        #expect(HouseholdRules.openFailure(
            status: 400,
            refusal: nil,
            body: "This profile's account is turned off on the server.",
            sentPin: false
        ) == .message("This profile's account is turned off on the server."))
        #expect(HouseholdRules.openFailure(status: 400, refusal: nil, body: "  ", sentPin: false) == .cannotOpenHere)
        #expect(HouseholdRules.openFailure(status: 401, refusal: nil, body: nil, sentPin: false) == .mainSignInRefused)
        #expect(HouseholdRules.openFailure(status: 403, refusal: "main-account-required", body: nil, sentPin: false) == .cannotOpenHere)
        #expect(HouseholdRules.openFailure(status: 403, refusal: "other-household", body: nil, sentPin: false) == .cannotOpenHere)
        #expect(HouseholdRules.openFailure(status: 403, refusal: "links-disabled", body: nil, sentPin: false) == .cannotOpenHere)
        #expect(HouseholdRules.openFailure(status: 404, refusal: nil, body: nil, sentPin: false) == .profileGone)
        #expect(HouseholdRules.openFailure(status: 429, refusal: nil, body: nil, sentPin: true) == .tooManyPins)
        #expect(HouseholdRules.openFailure(status: 500, refusal: nil, body: nil, sentPin: false) == .cannotOpenHere)
        #expect(HouseholdRules.openFailure(status: nil, refusal: nil, body: nil, sentPin: false) == .unreachable)
    }

    @Test
    func `a PIN asked for when none was sent means one was set elsewhere`() {
        // Opened without a PIN (the cached tile had none): ask for it and try once more.
        #expect(HouseholdRules.openFailure(status: 400, refusal: nil, body: "Invalid PIN code.", sentPin: false) == .pinNeeded)
        // The retry sends one, so a second refusal is a real wrong PIN (P8 unchanged).
        #expect(HouseholdRules.openFailure(status: 400, refusal: nil, body: "Invalid PIN code.", sentPin: true) == .wrongPin)
        // Other refusals aren't about a PIN: no prompt.
        #expect(HouseholdRules.openFailure(
            status: 400,
            refusal: nil,
            body: "This profile is not allowed on this device.",
            sentPin: false
        ) == .message("This profile is not allowed on this device."))
        #expect(HouseholdRules.openFailure(status: 400, refusal: nil, body: nil, sentPin: false) == .cannotOpenHere)
    }

    @Test
    func `a refused switch asks for the sign-in only when the list is refused too`() throws {
        let rows = try stagingRows()

        #expect(HouseholdRules.refusedSwitch(profileID: HouseholdFixtures.kidsID, mainID: main, list: .status(401)) == .mainSignInRefused)

        // The list is fine and no longer has the profile: deleted on another device.
        let withoutKids = rows.filter { $0.profileUserId != HouseholdFixtures.kidsID }
        #expect(HouseholdRules.refusedSwitch(profileID: HouseholdFixtures.kidsID, mainID: main, list: .rows(withoutKids)) == .profileGone)

        // Still listed (ids compared with sameID, P20): refused for another reason.
        #expect(HouseholdRules.refusedSwitch(
            profileID: "22222222-2222-2222-2222-222222222222",
            mainID: main,
            list: .rows(rows)
        ) == .cannotOpenHere)

        // An administrator's list has no main account (D15).
        var adminRows = withoutKids
        adminRows[0].isAdministrator = true
        #expect(HouseholdRules.refusedSwitch(profileID: HouseholdFixtures.kidsID, mainID: main, list: .rows(adminRows)) == .cannotOpenHere)

        #expect(HouseholdRules.refusedSwitch(profileID: HouseholdFixtures.kidsID, mainID: main, list: .status(404)) == .cannotOpenHere)
        #expect(HouseholdRules.refusedSwitch(profileID: HouseholdFixtures.kidsID, mainID: main, list: .status(500)) == .unreachable)
        #expect(HouseholdRules.refusedSwitch(profileID: HouseholdFixtures.kidsID, mainID: main, list: .unreachable) == .unreachable)
    }

    // MARK: - PIN entry (spec 5, owner Q1)

    @Test
    func `household PINs are 4 digits and the 4th submits`() {
        // Owner, 15 Nov; Homestead 1.7.5.103 takes only 4 digits (F6).
        #expect(HouseholdPinRules.length == 4)
        #expect(HouseholdPinRules.length == PinLength.default.rawValue)

        #expect(!HouseholdPinRules.isValid(""))
        #expect(!HouseholdPinRules.isValid("123"))
        #expect(HouseholdPinRules.isValid("1234"))
        #expect(!HouseholdPinRules.isValid("12345"))
        #expect(!HouseholdPinRules.isValid("123456"))
        #expect(!HouseholdPinRules.isValid("12a4"))

        #expect(!HouseholdPinRules.submitsOnDigit("1"))
        #expect(!HouseholdPinRules.submitsOnDigit("123"))
        #expect(HouseholdPinRules.submitsOnDigit("1234"))
        #expect(!HouseholdPinRules.submitsOnDigit("12a4"))
    }

    // MARK: - Copy

    @Test
    func `copy`() {
        #expect(HouseholdCopy.signInAgain(main: "Family") == "Sign in to Family again to use these profiles.")
        #expect(HouseholdCopy.manageFromMain(main: "Family") == "Manage household profiles from Family's Settings.")
        #expect(HouseholdCopy.pinPrompt(name: "Kids") == "Enter Kids's PIN")
        #expect(HouseholdCopy.tooManyPins == "Too many wrong PINs. Try again later.")
        #expect(HouseholdCopy.cannotOpenHere == "This profile can't be opened here.")

        #expect(HouseholdCopy.removeMainMessage(main: "Family", profileNames: []) == nil)
        #expect(HouseholdCopy.removeMainMessage(main: "Family", profileNames: ["Kids"])
            == "Remove Family from this Apple TV? Its household profile Kids goes too. Nothing is deleted on the server.")
        #expect(HouseholdCopy.removeMainMessage(main: "Family", profileNames: ["Kids", "Teen", "Tween"])
            == "Remove Family from this Apple TV? Its household profiles Kids, Teen and Tween go too. Nothing is deleted on the server.")
    }

    // MARK: - The administrator flag follows Homestead (owner, 16 Nov)

    @Test
    func `an account made non-admin on the server stops counting as an administrator once its list answers`() throws {
        let rows = try stagingRows()
        #expect(HouseholdRules.isAdministrator(after: .rows(rows), accountID: main, cached: true) == false)
    }

    @Test
    func `an account made an administrator counts as one once its list answers`() throws {
        var rows = try stagingRows()
        let index = try #require(rows.firstIndex { $0.isMaster && HouseholdRules.sameID($0.profileUserId, main) })
        rows[index].isAdministrator = true
        #expect(HouseholdRules.isAdministrator(after: .rows(rows), accountID: main, cached: false) == true)
    }

    @Test
    func `a main row that doesn't say whether it's an administrator leaves the stored flag alone`() throws {
        let json = Data(#"[{"ProfileUserId":"\#(main)","ProfileName":"Family","IsMaster":true}]"#.utf8)
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: json)
        #expect(rows.first?.isAdministratorStated == nil)
        #expect(HouseholdRules.isAdministrator(after: .rows(rows), accountID: main, cached: true) == true)
        #expect(HouseholdRules.isAdministrator(after: .rows(rows), accountID: main, cached: false) == false)
    }

    @Test
    func `another account's main row, or a refused list, leaves the stored flag alone`() {
        let other = HomesteadProfileRow(profileUserId: "someone-else", profileName: "Other", isMaster: true, isAdministrator: false)
        #expect(HouseholdRules.isAdministrator(after: .rows([other]), accountID: main, cached: true) == true)
        #expect(HouseholdRules.isAdministrator(after: .status(401), accountID: main, cached: true) == true)
    }

    @Test
    func `without its own main row, or without an answer, the stored flag stands`() {
        #expect(HouseholdRules.isAdministrator(after: .rows([]), accountID: main, cached: true) == true)
        #expect(HouseholdRules.isAdministrator(after: .status(404), accountID: main, cached: true) == true)
        #expect(HouseholdRules.isAdministrator(after: .unreachable, accountID: main, cached: false) == false)
    }

    // MARK: - Who's Watching (spec 4)

    private func household(refused: Bool = false) throws -> HouseholdRecord {
        var record = try #require(HouseholdRules.record(after: .rows(stagingRows()), accountID: main, previous: nil))
        record.mainSignInRefused = refused
        return record
    }

    @Test
    func `without a household Who's Watching is as today`() {
        let stored = [StoredProfile(id: "a", householdMainID: nil), StoredProfile(id: "b", householdMainID: nil)]

        #expect(HouseholdRules.tiles(stored: stored, records: [:]) == [.stored(id: "a"), .stored(id: "b")])
        #expect(HouseholdRules.tiles(
            stored: stored,
            records: ["a": HouseholdRecord(homestead: .absent, main: nil, profiles: [])]
        ) == [.stored(id: "a"), .stored(id: "b")])
    }

    @Test
    func `a household's profiles follow its main account, opened here or not`() throws {
        let stored = [
            StoredProfile(id: "alice", householdMainID: nil),
            StoredProfile(id: main, householdMainID: nil),
            // Kids has been opened on this TV; it's still drawn from the household list.
            StoredProfile(id: HouseholdFixtures.kidsID, householdMainID: main),
            StoredProfile(id: "zed", householdMainID: nil),
        ]

        let tiles = try HouseholdRules.tiles(stored: stored, records: [main: household()])

        #expect(tiles == [
            .stored(id: "alice"),
            .stored(id: main),
            .household(HouseholdTile(
                profileID: HouseholdFixtures.kidsID, mainID: main, name: "Kids", needsPin: true, isAvailable: true,
                pictureBackground: "#1F77B4"
            )),
            .household(HouseholdTile(
                profileID: HouseholdFixtures.teenID, mainID: main, name: "Teen", needsPin: false, isAvailable: true,
                pictureBackground: "#1F77B4"
            )),
            .household(HouseholdTile(
                profileID: HouseholdFixtures.tweenID, mainID: main, name: "Tween", needsPin: true, isAvailable: true,
                pictureBackground: "#1F77B4"
            )),
            .stored(id: "zed"),
        ])
        #expect(tiles.map(\.id) == [
            "alice",
            main,
            "household-\(HouseholdFixtures.kidsID)",
            "household-\(HouseholdFixtures.teenID)",
            "household-\(HouseholdFixtures.tweenID)",
            "zed"
        ])
    }

    @Test
    func `a refused main sign-in shows its profiles as unavailable`() throws {
        let tiles = try HouseholdRules.tiles(
            stored: [StoredProfile(id: main, householdMainID: nil)],
            records: [main: household(refused: true)]
        )

        #expect(tiles.count == 4)
        for case let .household(tile) in tiles {
            #expect(!tile.isAvailable)
        }
    }

    @Test
    func `without Homestead household profiles are hidden, stored or not`() throws {
        var record = try household()
        record.homestead = .absent
        let stored = [StoredProfile(id: main, householdMainID: nil), StoredProfile(id: HouseholdFixtures.kidsID, householdMainID: main)]

        #expect(HouseholdRules.tiles(stored: stored, records: [main: record]) == [.stored(id: main)])
    }

    @Test
    func `a stored household profile whose main account is gone is hidden`() {
        let stored = [StoredProfile(id: HouseholdFixtures.kidsID, householdMainID: main)]

        #expect(HouseholdRules.tiles(stored: stored, records: [:]).isEmpty)
    }

    @Test
    func `profiles deleted elsewhere are orphans only after a fresh list`() throws {
        var record = try household()
        record.profiles.removeAll { $0.id == HouseholdFixtures.kidsID }
        let stored = [
            StoredProfile(id: main, householdMainID: nil),
            StoredProfile(id: HouseholdFixtures.kidsID, householdMainID: main),
            StoredProfile(id: HouseholdFixtures.teenID, householdMainID: main),
            StoredProfile(id: "other-kid", householdMainID: "other-main"),
        ]

        #expect(HouseholdRules.orphanedProfiles(mainID: main, record: record, stored: stored) == [HouseholdFixtures.kidsID])

        record.mainSignInRefused = true
        #expect(HouseholdRules.orphanedProfiles(mainID: main, record: record, stored: stored).isEmpty)

        record.mainSignInRefused = false
        record.homestead = .absent
        #expect(HouseholdRules.orphanedProfiles(mainID: main, record: record, stored: stored).isEmpty)
        #expect(HouseholdRules.orphanedProfiles(mainID: main, record: nil, stored: stored).isEmpty)

        // A list without a main account (an administrator's, D15) never removes anything.
        record.homestead = .present
        record.main = nil
        #expect(HouseholdRules.orphanedProfiles(mainID: main, record: record, stored: stored).isEmpty)
    }

    @Test
    func `a profile renamed elsewhere is renamed here`() throws {
        let record = try household()
        let stored = [
            StoredProfile(id: HouseholdFixtures.kidsID, householdMainID: main),
            StoredProfile(id: HouseholdFixtures.teenID, householdMainID: main)
        ]

        let renamed = HouseholdRules.renamedProfiles(
            record: record,
            stored: stored,
            storedNames: [HouseholdFixtures.kidsID: "Little ones", HouseholdFixtures.teenID: "Teen"]
        )

        #expect(renamed == [HouseholdFixtures.kidsID: "Kids"])
    }
}
