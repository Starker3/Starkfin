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

struct HomesteadModelsTests {

    @Test
    func `decodes the staging list in PascalCase`() throws {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)

        #expect(rows.map(\.profileName) == ["Family", "Kids", "Teen", "Tween"])
        #expect(rows.map(\.isMaster) == [true, false, false, false])
        #expect(rows.map(\.requiresPin) == [true, true, false, true])
        #expect(rows.map(\.hasPin) == [true, true, false, true])
        #expect(rows.allSatisfy { $0.canOpen == true })
        #expect(rows.allSatisfy { $0.masterUserId == HouseholdFixtures.mainID })
        #expect(rows[0].avatarColor == "#1F77B4")
        #expect(rows[0].enabledFolders == nil)
        #expect(rows[1].allLibraries == true)
        #expect(rows[3].allLibraries == false)
        #expect(rows[3].enabledFolders == [HouseholdFixtures.moviesID])
    }

    @Test
    func `decodes the documented camelCase list`() throws {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.listCamelCase)

        #expect(rows == [
            HomesteadProfileRow(
                profileUserId: HouseholdFixtures.mainID,
                profileName: "Family",
                avatarColor: "#00A4DC",
                requiresPin: false,
                hasPin: false,
                isMaster: true,
                canOpen: true,
                masterUserId: HouseholdFixtures.mainID
            ),
        ])
    }

    @Test
    func `a row with only an id still decodes`() throws {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: Data(#"[{"ProfileUserId":"x","HasPin":true}]"#.utf8))

        #expect(rows[0].profileName == "")
        #expect(rows[0].hasPin)
        // A build without RequiresPin: asking for the PIN that exists is the safe reading.
        #expect(rows[0].requiresPin)
        #expect(!rows[0].isMaster)
        #expect(rows[0].canOpen == nil)
    }

    @Test
    func `BypassPinOnLocalNetwork is read when present and false when absent`() throws {
        let staging = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        #expect(staging.allSatisfy { !$0.bypassPinOnLocalNetwork })

        let bypass = try HomesteadJSON.decode(
            [HomesteadProfileRow].self,
            from: Data(#"[{"ProfileUserId":"x","RequiresPin":false,"HasPin":true,"BypassPinOnLocalNetwork":true}]"#.utf8)
        )
        #expect(bypass[0].bypassPinOnLocalNetwork)
        #expect(bypass[0].hasPin)
        #expect(!bypass[0].requiresPin)
        #expect(HouseholdMember(row: bypass[0]).bypassPinOnLocalNetwork)

        let camel = try HomesteadJSON.decode(
            [HomesteadProfileRow].self,
            from: Data(#"[{"profileUserId":"x","hasPin":true,"bypassPinOnLocalNetwork":true}]"#.utf8)
        )
        #expect(camel[0].bypassPinOnLocalNetwork)

        let absent = try HomesteadJSON.decode([HomesteadProfileRow].self, from: Data(#"[{"ProfileUserId":"x","HasPin":true}]"#.utf8))
        #expect(!absent[0].bypassPinOnLocalNetwork)
    }

    @Test
    func `a household member stored before the LAN skip was kept still decodes`() throws {
        let stored = Data(#"{"id":"x","name":"Kids","requiresPin":true,"hasPin":true,"allLibraries":true}"#.utf8)
        let member = try JSONDecoder().decode(HouseholdMember.self, from: stored)
        #expect(member.hasPin)
        #expect(!member.bypassPinOnLocalNetwork)

        let roundTrip = HouseholdMember(id: "x", name: "Kids", requiresPin: false, hasPin: true, bypassPinOnLocalNetwork: true)
        #expect(try JSONDecoder().decode(HouseholdMember.self, from: JSONEncoder().encode(roundTrip)) == roundTrip)
    }

    @Test
    func `IsAdministrator is read when present and false when absent`() throws {
        let admin = try HomesteadJSON.decode(
            [HomesteadProfileRow].self,
            from: Data(#"[{"ProfileUserId":"x","IsMaster":true,"IsAdministrator":true}]"#.utf8)
        )
        #expect(admin[0].isAdministrator)

        let notAdmin = try HomesteadJSON.decode([HomesteadProfileRow].self, from: Data(#"[{"ProfileUserId":"x","IsMaster":true}]"#.utf8))
        #expect(!notAdmin[0].isAdministrator)
    }

    @Test
    func `decodes ratings and libraries`() throws {
        let ratings = try HomesteadJSON.decode(HomesteadRatings.self, from: HouseholdFixtures.ratings)
        #expect(ratings.country == "NZ")
        #expect(ratings.ratings.map(\.score) == [0, 13, 15, 16, 18])
        #expect(ratings.ratings[0].labels == ["Exempt", "G"])

        let libraries = try HomesteadJSON.decode([HomesteadLibrary].self, from: HouseholdFixtures.libraries)
        #expect(libraries == [
            HomesteadLibrary(id: HouseholdFixtures.moviesID, name: "Movies", collectionType: "movies"),
            HomesteadLibrary(id: HouseholdFixtures.showsID, name: "Shows", collectionType: "tvshows"),
        ])
    }

    @Test
    func `decodes switch and create results`() throws {
        let switched = try HomesteadJSON.decode(HomesteadSwitchResult.self, from: HouseholdFixtures.switchResult)
        #expect(switched == HomesteadSwitchResult(
            activeProfileToken: "0123456789abcdef0123456789abcdef",
            jellyfinUserId: HouseholdFixtures.kidsID
        ))

        let created = try HomesteadJSON.decode(HomesteadCreateResult.self, from: HouseholdFixtures.createResult)
        #expect(created == HomesteadCreateResult(profileUserId: "55555555555555555555555555555555", profileName: "QA Test"))
    }

    @Test
    func `request bodies are camelCase and leave out what isn't set`() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        let create = HomesteadProfileFields(profileName: "Kids", maxParentalRating: "0", masterPin: "2468")
        #expect(try String(decoding: encoder.encode(create), as: UTF8.self)
            == #"{"masterPin":"2468","maxParentalRating":"0","profileName":"Kids"}"#)

        // Homestead's update: an empty PIN clears it.
        let clearPin = HomesteadProfileFields(profileId: HouseholdFixtures.kidsID, profileName: "Kids", pin: "")
        #expect(try String(decoding: encoder.encode(clearPin), as: UTF8.self)
            == #"{"pin":"","profileId":"22222222222222222222222222222222","profileName":"Kids"}"#)

        let open = HomesteadPinRequest(profileId: HouseholdFixtures.teenID, pin: nil)
        #expect(try String(decoding: encoder.encode(open), as: UTF8.self)
            == #"{"profileId":"33333333333333333333333333333333"}"#)

        let delete = HomesteadDeleteRequest(profileId: HouseholdFixtures.kidsID, masterPin: "2468")
        #expect(try String(decoding: encoder.encode(delete), as: UTF8.self)
            == #"{"masterPin":"2468","profileId":"22222222222222222222222222222222"}"#)
    }

    @Test
    func `the app calls Homestead's routes and reads its refusal header`() {
        #expect(HomesteadAPI.basePath == "/plugins/homestead/")
        #expect(HomesteadAPI.refusalHeader == "X-Homestead-Refusal")
    }

    @Test
    func `a household record stored before the Homestead rename still decodes`() throws {
        let stored = Data(#"{"bonfire":"present","mainSignInRefused":true,"profiles":[]}"#.utf8)
        let record = try JSONDecoder().decode(HouseholdRecord.self, from: stored)
        #expect(record.homestead == .present)
        #expect(record.mainSignInRefused)
        #expect(record.main == nil)

        let roundTrip = HouseholdRecord(homestead: .absent, main: HouseholdMember(id: "x", name: "Main"), profiles: [])
        let encoded = try JSONEncoder().encode(roundTrip)
        #expect(String(decoding: encoded, as: UTF8.self).contains(#""homestead":"absent""#))
        #expect(try JSONDecoder().decode(HouseholdRecord.self, from: encoded) == roundTrip)
    }
}
