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

struct HouseholdFormRulesTests {

    private let main = HouseholdFixtures.mainID
    private let movies = HouseholdFixtures.moviesID
    private let shows = HouseholdFixtures.showsID

    private func ratings() throws -> [HomesteadRating] {
        try HomesteadJSON.decode(HomesteadRatings.self, from: HouseholdFixtures.ratings).ratings
    }

    private func libraries() throws -> [HomesteadLibrary] {
        try HomesteadJSON.decode([HomesteadLibrary].self, from: HouseholdFixtures.libraries)
    }

    private func household() throws -> HouseholdRecord {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        return try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))
    }

    // MARK: - Age limit (spec 6, plan D10; owner 16 Nov)

    private func liveRatings() throws -> [HomesteadRating] {
        try HomesteadJSON.decode(HomesteadRatings.self, from: HouseholdFixtures.liveRatings).ratings
    }

    @Test
    func `the live server's list gives G, PG and PG-13, then its own ratings above 13, then No limit`() throws {
        let options = try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: nil, current: nil)

        #expect(options.map(\.title) == [
            "Up to G", "Up to PG", "Up to PG-13", "Up to 14", "Up to R15", "Up to RP16 / M / R16",
            "Up to RP18 / R18 / GA", "No limit",
        ])
        #expect(options.map(\.score) == [0, 10, 13, 14, 15, 16, 18, nil])
        #expect(HouseholdFormRules.defaultRating(options) == 0)
    }

    @Test
    func `the server's groups at 0, 10 and 13 are replaced, not listed again`() throws {
        let options = try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: nil, current: nil)

        #expect(options.filter { ($0.score ?? .max) <= 13 }.map(\.title) == ["Up to G", "Up to PG", "Up to PG-13"])
        #expect(!options.contains { $0.title.contains("RP13") || $0.title.contains("Exempt") })
    }

    @Test
    func `Homestead's list gives the same three, then the rest as labelled today`() throws {
        let options = try HouseholdFormRules.ratingOptions(ratings(), mainLimit: nil, current: nil)

        #expect(options.map(\.title) == [
            "Up to G", "Up to PG", "Up to PG-13", "Up to R15", "Up to RP16 / M", "Up to RP18", "No limit",
        ])
        #expect(options.map(\.score) == [0, 10, 13, 15, 16, 18, nil])
    }

    @Test
    func `the three fixed options come whatever the server's country`() {
        let us = [
            HomesteadRating(score: 0, labels: ["G", "TV-G"]),
            HomesteadRating(score: 10, labels: ["PG", "TV-PG"]),
            HomesteadRating(score: 13, labels: ["PG-13"]),
            HomesteadRating(score: 17, labels: ["R", "TV-MA"]),
            HomesteadRating(score: 18, labels: ["NC-17"]),
        ]
        let germany = [
            HomesteadRating(score: 0, labels: ["FSK-0"]),
            HomesteadRating(score: 6, labels: ["FSK-6"]),
            HomesteadRating(score: 12, labels: ["FSK-12"]),
            HomesteadRating(score: 16, labels: ["FSK-16"]),
            HomesteadRating(score: 18, labels: ["FSK-18"]),
        ]

        #expect(HouseholdFormRules.ratingOptions(us, mainLimit: nil, current: nil).map(\.title) == [
            "Up to G", "Up to PG", "Up to PG-13", "Up to R / TV-MA", "Up to NC-17", "No limit",
        ])
        // Only the groups above 13 follow the fixed three.
        #expect(HouseholdFormRules.ratingOptions(germany, mainLimit: nil, current: nil).map(\.title) == [
            "Up to G", "Up to PG", "Up to PG-13", "Up to FSK-16", "Up to FSK-18", "No limit",
        ])
    }

    @Test
    func `with no server list, the fixed three and ages 16 and 18`() {
        let options = HouseholdFormRules.ratingOptions([], mainLimit: nil, current: nil)

        #expect(options.map(\.title) == [
            "Up to G", "Up to PG", "Up to PG-13", "Up to age 16", "Up to age 18", "No limit",
        ])
        #expect(options.map(\.score) == [0, 10, 13, 16, 18, nil])
        #expect(HouseholdFormRules.ratingOptions([], mainLimit: 16, current: nil).map(\.score) == [0, 10, 13, 16])
    }

    @Test
    func `age limits never go above the main account's own`() throws {
        #expect(try HouseholdFormRules.ratingOptions(ratings(), mainLimit: 15, current: nil).map(\.score) == [0, 10, 13, 15])
        #expect(try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: 13, current: nil).map(\.score) == [0, 10, 13])
        #expect(try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: 12, current: nil).map(\.title) == [
            "Up to G", "Up to PG",
        ])
        #expect(try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: 0, current: nil).map(\.score) == [0])
    }

    @Test
    func `a stored limit above the main account's own is not offered`() throws {
        #expect(try HouseholdFormRules.ratingOptions(ratings(), mainLimit: 15, current: 18).map(\.score) == [0, 10, 13, 15])
        #expect(try HouseholdFormRules.ratingOptions(ratings(), mainLimit: 15, current: 6).map(\.score) == [0, 6, 10, 13, 15])
    }

    @Test
    func `fields never go above or without the main account's limit`() throws {
        let libraries = try libraries()
        let none = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID, name: "Kids", avatarColor: nil, rating: nil, mainLimit: 15,
            libraries: .all, libraryList: libraries, pin: .keep, masterPin: nil
        )
        let above = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID, name: "Kids", avatarColor: nil, rating: 18, mainLimit: 15,
            libraries: .all, libraryList: libraries, pin: .keep, masterPin: nil
        )
        let create = HouseholdFormRules.createFields(
            name: "Kids", avatarColor: nil, rating: nil, mainLimit: 13,
            libraries: .all, libraryList: libraries, pin: nil, masterPin: nil
        )
        #expect(none.maxParentalRating == "15")
        #expect(above.maxParentalRating == "15")
        #expect(create.maxParentalRating == "13")
    }

    @Test
    func `a stored limit that isn't listed still shows`() throws {
        let options = try HouseholdFormRules.ratingOptions(ratings(), mainLimit: nil, current: 6)

        #expect(options.map(\.score) == [0, 6, 10, 13, 15, 16, 18, nil])
        #expect(HouseholdFormRules.ratingTitle(for: 6, in: options) == "Up to age 6")
        #expect(HouseholdFormRules.ratingTitle(for: nil, in: options) == "No limit")
        #expect(HouseholdFormRules.ratingTitle(HomesteadRating(score: 7, labels: [])) == "Up to age 7")

        // A server group below 13 isn't offered, but a profile already on it keeps it.
        let germany = [HomesteadRating(score: 12, labels: ["FSK-12"]), HomesteadRating(score: 16, labels: ["FSK-16"])]
        let kept = HouseholdFormRules.ratingOptions(germany, mainLimit: nil, current: 12)
        #expect(kept.map(\.score) == [0, 10, 12, 13, 16, nil])
        #expect(HouseholdFormRules.ratingTitle(for: 12, in: kept) == "Up to age 12")
    }

    @Test
    func `a stored PG-13 or listed limit is shown by its option's name`() throws {
        let pg13 = try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: nil, current: 13)
        let r16 = try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: nil, current: 16)
        let between = try HouseholdFormRules.ratingOptions(liveRatings(), mainLimit: nil, current: 17)

        #expect(pg13.map(\.score) == [0, 10, 13, 14, 15, 16, 18, nil])
        #expect(HouseholdFormRules.ratingTitle(for: 13, in: pg13) == "Up to PG-13")
        #expect(HouseholdFormRules.ratingTitle(for: 16, in: r16) == "Up to RP16 / M / R16")
        #expect(between.map(\.score) == [0, 10, 13, 14, 15, 16, 17, 18, nil])
        #expect(HouseholdFormRules.ratingTitle(for: 17, in: between) == "Up to age 17")
    }

    @Test
    func `the age limit footer says limits below R18 hide unrated items`() {
        #expect(HouseholdCopy.ageLimitFooter(main: "Family") ==
            "Never above Family's own limit.\nLimits below R18 also hide anything without a rating.")
    }

    // MARK: - Libraries (spec 6)

    @Test
    func `libraries are All or a choice, sent in the server's order`() throws {
        let record = try household()
        let libraries = try libraries()

        #expect(HouseholdFormRules.libraryChoice(for: record.profiles[0]) == .all)
        #expect(HouseholdFormRules.libraryChoice(for: record.profiles[2]) == .only([movies]))

        #expect(HouseholdFormRules.enabledFolders(.all, libraries: libraries) == nil)
        #expect(HouseholdFormRules.enabledFolders(.only([shows, movies]), libraries: libraries) == [movies, shows])
        #expect(HouseholdFormRules.enabledFolders(.only([]), libraries: libraries) == [])

        #expect(HouseholdFormRules.librariesTitle(.all, libraries: libraries) == "All")
        #expect(HouseholdFormRules.librariesTitle(.only([movies, shows]), libraries: libraries) == "Movies and Shows")
        #expect(HouseholdFormRules.librariesTitle(.only([]), libraries: libraries) == "None")
    }

    @Test
    func `turning one library off from All keeps the others`() throws {
        let libraries = try libraries()

        let choice = HouseholdFormRules.toggling(movies, in: .all, libraries: libraries)
        #expect(choice == .only([shows]))
        #expect(HouseholdFormRules.toggling(movies, in: choice, libraries: libraries) == .only([movies, shows]))
    }

    // MARK: - Fields

    @Test
    func `avatar colours and names`() {
        #expect(HouseholdFormRules.avatarColor(BuiltInAvatar.stored("star")) == "#5A54D6")
        #expect(HouseholdFormRules.avatarColor(nil) == nil)
        #expect(HouseholdFormRules.trimmedName("  Kids ") == "Kids")
        #expect(HouseholdFormRules.trimmedName("   ") == nil)
    }

    @Test
    func `create sends what's chosen and leaves out the rest`() throws {
        let fields = try HouseholdFormRules.createFields(
            name: "QA Test",
            avatarColor: "#5A54D6",
            rating: 0,
            mainLimit: nil,
            libraries: .only([movies]),
            libraryList: libraries(),
            pin: nil,
            masterPin: "2468"
        )

        #expect(fields == HomesteadProfileFields(
            profileName: "QA Test",
            avatarColor: "#5A54D6",
            maxParentalRating: "0",
            enabledFolders: [movies],
            masterPin: "2468"
        ))
    }

    @Test
    func `an update always sends the name, colour, limit and libraries (plan D3)`() throws {
        let libraries = try libraries()

        let keep = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID,
            name: "Kids",
            avatarColor: "#1F77B4",
            rating: 13,
            mainLimit: nil,
            libraries: .all,
            libraryList: libraries,
            pin: .keep,
            masterPin: "2468"
        )
        #expect(keep == HomesteadProfileFields(
            profileId: HouseholdFixtures.kidsID,
            profileName: "Kids",
            avatarColor: "#1F77B4",
            maxParentalRating: "13",
            masterPin: "2468"
        ))

        let set = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID, name: "Kids", avatarColor: nil, rating: nil,
            mainLimit: nil,
            libraries: .all, libraryList: libraries, pin: .set("1357"), masterPin: nil
        )
        #expect(set.pin == "1357")
        #expect(set.maxParentalRating == nil)

        let remove = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID, name: "Kids", avatarColor: nil, rating: nil,
            mainLimit: nil,
            libraries: .all, libraryList: libraries, pin: .remove, masterPin: nil
        )
        #expect(remove.pin == "")
    }

    // MARK: - The main account's PIN (spec 4a, plan D4)

    @Test
    func `the main PIN is checked here when this TV has it, else by Homestead`() {
        #expect(HouseholdFormRules.mainPinStep(localPin: "2468", serverHasPin: true) == .local)
        #expect(HouseholdFormRules.mainPinStep(localPin: "2468", serverHasPin: false) == .local)
        #expect(HouseholdFormRules.mainPinStep(localPin: nil, serverHasPin: true) == .serverOnly)
        #expect(HouseholdFormRules.mainPinStep(localPin: "", serverHasPin: true) == .serverOnly)
        #expect(HouseholdFormRules.mainPinStep(localPin: nil, serverHasPin: false) == MainPinStep.none)
    }

    // MARK: - Add profile on Who's Watching (spec 4a, plan D13)

    @Test
    func `without a household Add profile goes straight to sign-in`() throws {
        #expect(HouseholdFormRules.addProfileChoices([]) == nil)

        var absent = try household()
        absent.homestead = .absent
        #expect(HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: main, mainName: "Family", record: absent, mainHasLocalPin: true, mainType: .full),
        ]) == nil)
    }

    // MARK: - The first household profile from Who's Watching (owner, 16 Nov)

    private func noProfilesYet(serverPin: Bool = false) throws -> HouseholdRecord {
        var record = try household()
        record.profiles = []
        record.main?.hasPin = serverPin
        return record
    }

    @Test
    func `a Full main account with no profiles yet is offered its first profile`() throws {
        let choices = try HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: main, mainName: "starker3", record: noProfilesYet(), mainHasLocalPin: false, mainType: .full),
        ])

        #expect(choices == [.newHouseholdProfile(mainID: main, mainName: "starker3", isAvailable: true), .signIn])
        #expect(choices?.map(\.title) == ["New profile for starker3", "Sign in to another account"])
    }

    @Test
    func `the first profile's hint says a household PIN is set first`() throws {
        #expect(try HouseholdFormRules.addProfileHints([
            HouseholdAddInput(mainID: main, mainName: "starker3", record: noProfilesYet(), mainHasLocalPin: false, mainType: .full),
        ]) == ["Adding a profile to starker3 sets a household PIN first."])
        #expect(try HouseholdFormRules.addProfileHints([
            HouseholdAddInput(
                mainID: main,
                mainName: "starker3",
                record: noProfilesYet(serverPin: true),
                mainHasLocalPin: false,
                mainType: .full
            ),
        ])
        .isEmpty)
    }

    @Test
    func `a main account with no profiles yet that isn't Full on this TV is never offered, and gets no hint`() throws {
        for type in [ProfileType.restricted, nil] {
            #expect(try HouseholdFormRules.addProfileChoices([
                HouseholdAddInput(mainID: main, mainName: "Family", record: noProfilesYet(), mainHasLocalPin: false, mainType: type),
            ]) == nil)
            #expect(try HouseholdFormRules.addProfileHints([
                HouseholdAddInput(mainID: main, mainName: "Family", record: noProfilesYet(), mainHasLocalPin: false, mainType: type),
            ])
            .isEmpty)
        }
    }

    @Test
    func `a household main with profiles keeps its offer whatever its type here, as before`() throws {
        for type in [ProfileType.restricted, nil] {
            #expect(try HouseholdFormRules.addProfileChoices([
                HouseholdAddInput(mainID: main, mainName: "Family", record: household(), mainHasLocalPin: true, mainType: type),
            ]) == [.newHouseholdProfile(mainID: main, mainName: "Family", isAvailable: true), .signIn])
        }

        var noPin = try household()
        noPin.main?.hasPin = false
        #expect(HouseholdFormRules.addProfileHints([
            HouseholdAddInput(mainID: main, mainName: "Family", record: noPin, mainHasLocalPin: false, mainType: .restricted),
        ]) == ["Adding a profile to Family sets a household PIN first."])
    }

    @Test
    func `only the Full main accounts are offered`() throws {
        let choices = try HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: "kid", mainName: "Kid", record: noProfilesYet(), mainHasLocalPin: false, mainType: .restricted),
            HouseholdAddInput(mainID: main, mainName: "Dad", record: noProfilesYet(), mainHasLocalPin: true, mainType: .full),
        ])
        #expect(choices == [.newHouseholdProfile(mainID: main, mainName: "Dad", isAvailable: true), .signIn])
    }

    @Test
    func `an account Homestead hasn't made a main isn't offered`() throws {
        var notMain = try household()
        notMain.main = nil
        notMain.profiles = []
        #expect(HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: main, mainName: "Family", record: notMain, mainHasLocalPin: false, mainType: .full),
        ]) == nil)
    }

    @Test
    func `with a household Add profile asks what to add`() throws {
        let choices = try HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: main, mainName: "Family", record: household(), mainHasLocalPin: true, mainType: .full),
        ])

        #expect(choices == [.newHouseholdProfile(mainID: main, mainName: "Family", isAvailable: true), .signIn])
        #expect(choices?.map(\.title) == ["New profile for Family", "Sign in to another account"])
    }

    @Test
    func `a refused main sign-in asks to sign in again first`() throws {
        var refused = try household()
        refused.mainSignInRefused = true
        let choices = HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: main, mainName: "Family", record: refused, mainHasLocalPin: true, mainType: .full),
        ])

        #expect(choices?.first?.title == "Sign in to Family again first")
    }

    @Test
    func `an administrator main account never gets the household choice (D15)`() throws {
        let admin = HouseholdRules.record(
            after: .rows([HomesteadProfileRow(profileUserId: main, profileName: "Admin", isMaster: true, isAdministrator: true)]),
            accountID: main,
            previous: nil
        )
        let record = try #require(admin)

        #expect(HouseholdFormRules.addProfileChoices([
            HouseholdAddInput(mainID: main, mainName: "Admin", record: record, mainHasLocalPin: false, mainType: .full),
        ]) == nil)
        #expect(HouseholdFormRules.addProfileHints([
            HouseholdAddInput(mainID: main, mainName: "Admin", record: record, mainHasLocalPin: false, mainType: .full),
        ])
        .isEmpty)
    }

    @Test
    func `a main account without a PIN gets the hint`() throws {
        var noPin = try household()
        noPin.main?.hasPin = false

        #expect(HouseholdFormRules.addProfileHints([
            HouseholdAddInput(mainID: main, mainName: "Family", record: noPin, mainHasLocalPin: false, mainType: .full),
        ]) == ["Adding a profile to Family sets a household PIN first."])
        #expect(HouseholdFormRules.addProfileHints([
            HouseholdAddInput(mainID: main, mainName: "Family", record: noPin, mainHasLocalPin: true, mainType: .full),
        ])
        .isEmpty)
        #expect(try HouseholdFormRules.addProfileHints([
            HouseholdAddInput(mainID: main, mainName: "Family", record: household(), mainHasLocalPin: false, mainType: .full),
        ])
        .isEmpty)
    }

    // MARK: - Errors (spec 6)

    @Test
    func `management refusals read plainly`() {
        #expect(HouseholdFormRules
            .manageFailure(status: 400, body: "Invalid Master PIN code.", mainName: "Family") == "That isn't Family's household PIN.")
        #expect(HouseholdFormRules.manageFailure(status: 400, body: "A profile with this name already exists.", mainName: "Family")
            == "A profile with this name already exists.")
        #expect(HouseholdFormRules.manageFailure(status: 400, body: nil, mainName: "Family") == "Couldn't save the change. Try again.")
        #expect(HouseholdFormRules.manageFailure(status: 401, body: nil, mainName: "Family") == "Sign in to Family again first.")
        #expect(HouseholdFormRules
            .manageFailure(status: 404, body: nil, mainName: "Family") == "This profile isn't in the household any more.")
        #expect(HouseholdFormRules.manageFailure(status: 429, body: nil, mainName: "Family") == "Too many wrong PINs. Try again later.")
        #expect(HouseholdFormRules.manageFailure(status: 500, body: nil, mainName: "Family") == "Couldn't save the change. Try again.")
        #expect(HouseholdFormRules.manageFailure(status: nil, body: nil, mainName: "Family") == "Couldn't reach the server. Try again.")
    }

    // MARK: - Profile type (final review I2)

    @Test
    func `a new household profile can be Full only when its main account is Full here`() {
        #expect(HouseholdFormRules.typeOptions(main: ProfileSummary(id: main, type: .full)) == [.restricted, .full])
        #expect(HouseholdFormRules.typeOptions(main: ProfileSummary(id: main, type: .restricted)) == [.restricted])
        // Still choosing its type, untyped, or missing: not Full yet.
        #expect(HouseholdFormRules.typeOptions(main: ProfileSummary(id: main, type: .full, isNew: true)) == [.restricted])
        #expect(HouseholdFormRules.typeOptions(main: ProfileSummary(id: main, type: nil)) == [.restricted])
        #expect(HouseholdFormRules.typeOptions(main: nil) == [.restricted])
    }

    @Test
    func `a type that isn't offered is created as Restricted`() {
        #expect(HouseholdFormRules.allowedType(.full, options: [.restricted]) == .restricted)
        #expect(HouseholdFormRules.allowedType(.full, options: [.restricted, .full]) == .full)
        #expect(HouseholdFormRules.allowedType(.restricted, options: [.restricted]) == .restricted)
    }
}
