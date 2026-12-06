//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit
import Testing

/// NER-1082: a household profile's tile shows its built-in avatar, else its picture in Homestead, else its initial.
struct HouseholdAvatarRulesTests {

    private let server = URL(string: "http://tv.example:8096")!
    private let picture = "/plugins/homestead/image/0000c0de-0000-4000-8000-00000000a001?v=639321018294158398"

    // MARK: - Order

    @Test
    func `the built-in avatar chosen on this device comes first`() throws {
        let fox = try #require(BuiltInAvatar.stored("paw"))

        #expect(HouseholdAvatarRules
            .source(builtInAvatarID: "paw", profileImage: picture, serverURL: server, name: "Maya") == .builtIn(fox))
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "paw", profileImage: nil, serverURL: server, name: "Maya") == .builtIn(fox))
    }

    @Test
    func `otherwise the picture in Homestead, with the initial until it loads`() throws {
        let url = try #require(URL(string: "http://tv.example:8096" + picture))

        #expect(HouseholdAvatarRules.source(builtInAvatarID: "", profileImage: picture, serverURL: server, name: "maya")
            == .picture(url, initial: "M"))
        // An id from a newer build that this one doesn't know is no choice, as everywhere else.
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "unknown", profileImage: picture, serverURL: server, name: "Maya")
            == .picture(url, initial: "M"))
    }

    @Test
    func `otherwise the initial, with nothing fetched`() {
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "", profileImage: nil, serverURL: server, name: "sam") == .initial("S"))
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "", profileImage: "", serverURL: server, name: "Sam") == .initial("S"))
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "", profileImage: "  ", serverURL: server, name: "Sam") == .initial("S"))
        // No server known for its main account: nothing to load from.
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "", profileImage: picture, serverURL: nil, name: "Sam") == .initial("S"))
        #expect(HouseholdAvatarRules.source(builtInAvatarID: "", profileImage: nil, serverURL: server, name: "") == .initial(""))
    }

    // MARK: - The picture's address

    @Test
    func `a server path goes on the server's address, keeping the path it lives under`() throws {
        #expect(HouseholdAvatarRules.pictureURL(profileImage: picture, serverURL: server)?.absoluteString
            == "http://tv.example:8096" + picture)
        #expect(try HouseholdAvatarRules.pictureURL(
            profileImage: picture,
            serverURL: #require(URL(string: "https://tv.example/jellyfin/"))
        )?
            .absoluteString == "https://tv.example/jellyfin" + picture)
        #expect(try HouseholdAvatarRules.pictureURL(
            profileImage: picture,
            serverURL: #require(URL(string: "https://tv.example/jellyfin?x=1"))
        )?
            .absoluteString == "https://tv.example/jellyfin" + picture)
    }

    @Test
    func `the version stays, so a changed picture is a new address`() {
        let url = HouseholdAvatarRules.pictureURL(profileImage: picture, serverURL: server)

        #expect(url?.query == "v=639321018294158398")
    }

    @Test
    func `an http(s) link is loaded as it is`() {
        #expect(HouseholdAvatarRules.pictureURL(profileImage: "https://pics.example/maya.png", serverURL: server)?.absoluteString
            == "https://pics.example/maya.png")
        #expect(HouseholdAvatarRules.pictureURL(profileImage: "HTTP://pics.example/maya.png", serverURL: server) != nil)
    }

    @Test
    func `anything else is no picture`() {
        for value in [
            "data:image/png;base64,AAAA",
            "file:///etc/hosts",
            "javascript:alert(1)",
            "plugins/homestead/image/x",
            "//other.example/x.png",
            "https://",
        ] {
            #expect(HouseholdAvatarRules.pictureURL(profileImage: value, serverURL: server) == nil, "\(value)")
        }
        #expect(HouseholdAvatarRules.pictureURL(profileImage: nil, serverURL: server) == nil)
    }

    // MARK: - The colour behind it

    @Test
    func `Homestead's colour paints behind the picture unless it's transparent`() {
        #expect(HouseholdAvatarRules.pictureBackground("#F97316") == 0xF97316)
        #expect(HouseholdAvatarRules.pictureBackground("a855f7") == 0xA855F7)
        #expect(HouseholdAvatarRules.pictureBackground(nil) == nil)
        #expect(HouseholdAvatarRules.pictureBackground("#FFF") == nil)
        #expect(HouseholdAvatarRules.pictureBackground("#GGGGGG") == nil)
        #expect(HouseholdAvatarRules.pictureBackground("red") == nil)

        #expect(HouseholdMember(id: "a", name: "A", avatarColor: "#F97316").pictureBackground == "#F97316")
        #expect(HouseholdMember(id: "a", name: "A", avatarColor: "#F97316", transparentAvatar: true).pictureBackground == nil)
    }

    // MARK: - From the list to the tile

    @Test
    func `the list's picture reaches the profile's tile`() throws {
        let data = Data("""
        [{"ProfileUserId":"m","ProfileName":"Harper","AvatarColor":"#00A4DC","IsMaster":true,"MasterUserId":"m"},
         {"ProfileUserId":"p","ProfileName":"Maya","AvatarColor":"#F97316","TransparentAvatar":false,"IsMaster":false,
          "ProfileImage":"\(picture)","MasterUserId":"m"},
         {"ProfileUserId":"q","ProfileName":"Leo","AvatarColor":"#22C55E","TransparentAvatar":true,"IsMaster":false,
          "MasterUserId":"m"}]
        """.utf8)
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: data)

        #expect(rows.map(\.profileImage) == [nil, picture, nil])
        #expect(rows.map(\.transparentAvatar) == [false, false, true])

        let record = try #require(HouseholdRules.record(after: .rows(rows), accountID: "m", previous: nil))
        let tiles = HouseholdRules.tiles(stored: [StoredProfile(id: "m", householdMainID: nil)], records: ["m": record])

        #expect(tiles == [
            .stored(id: "m"),
            .household(HouseholdTile(
                profileID: "p", mainID: "m", name: "Maya", needsPin: false, isAvailable: true,
                profileImage: picture, pictureBackground: "#F97316"
            )),
            .household(HouseholdTile(profileID: "q", mainID: "m", name: "Leo", needsPin: false, isAvailable: true)),
        ])
    }

    @Test
    func `the picture is kept with the household on this device, and an older record still reads`() throws {
        let member = HouseholdMember(id: "p", name: "Maya", avatarColor: "#F97316", profileImage: picture)
        let record = HouseholdRecord(homestead: .present, main: nil, profiles: [member])

        let decoded = try JSONDecoder().decode(HouseholdRecord.self, from: JSONEncoder().encode(record))
        #expect(decoded.profiles.first?.profileImage == picture)

        let older = Data("""
        {"homestead":"present","mainSignInRefused":false,"profiles":[{"id":"p","name":"Maya","requiresPin":false,
         "hasPin":false,"allLibraries":true}]}
        """.utf8)
        let olderRecord = try JSONDecoder().decode(HouseholdRecord.self, from: older)
        #expect(olderRecord.profiles.first?.profileImage == nil)
        #expect(olderRecord.profiles.first?.transparentAvatar == false)
    }

    // MARK: - iOS's profile button (NER-992)

    @Test
    func `the open household profile's avatar shows its picture too`() throws {
        let url = try #require(HouseholdAvatarRules.pictureURL(profileImage: picture, serverURL: server))
        let star = try #require(BuiltInAvatar.stored("star"))

        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "", householdName: "maya", householdPicture: url)
            == .householdPicture(url, initial: "M"))
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "star", householdName: "Maya", householdPicture: url) == .builtIn(star))
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "", householdName: "Maya", householdPicture: nil) == .initial("M"))
        // Not a household profile: its own Jellyfin picture, as before.
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "", householdName: nil, householdPicture: url) == .picture)
    }
}
