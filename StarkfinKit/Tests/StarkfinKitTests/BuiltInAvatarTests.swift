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

/// The built-in avatars: symbols, and the cartoon pictures (NER-1080).
struct BuiltInAvatarTests {

    // MARK: - The list

    @Test
    func `every avatar has its own id and a title`() {
        let ids = BuiltInAvatar.all.map(\.id)

        #expect(Set(ids).count == ids.count)
        #expect(!ids.contains(""))
        #expect(BuiltInAvatar.all.allSatisfy { !$0.title.isEmpty })
        #expect(Set(BuiltInAvatar.all.map(\.title)).count == ids.count)
    }

    @Test
    func `the symbol avatars keep their stored ids, symbols and colours`() {
        let symbols: [(id: String, title: String, symbol: String, color: UInt32)] = [
            ("star", "Star", "star.fill", 0x5A54D6),
            ("moon", "Moon", "moon.stars.fill", 0x2F5D9E),
            ("flame", "Flame", "flame.fill", 0xC2410C),
            ("leaf", "Leaf", "leaf.fill", 0x299A5D),
            ("paw", "Paw", "pawprint.fill", 0x8B5E34),
            ("bolt", "Bolt", "bolt.fill", 0xB45309),
            ("crown", "Crown", "crown.fill", 0x9D3D8C),
            ("game", "Game", "gamecontroller.fill", 0x0E7490),
        ]

        for expected in symbols {
            let avatar = BuiltInAvatar.stored(expected.id)
            #expect(avatar?.title == expected.title)
            #expect(avatar?.artwork == .symbol(expected.symbol))
            #expect(avatar?.systemImage == expected.symbol)
            #expect(avatar?.pictureName == nil)
            #expect(avatar?.color == expected.color)
        }
    }

    @Test
    func `the cartoon pictures resolve by their ids`() {
        let pictures: [(id: String, title: String)] = [
            ("fox", "Fox"),
            ("bear", "Bear"),
            ("owl", "Owl"),
            ("cat", "Cat"),
            ("rabbit", "Rabbit"),
            ("panda", "Panda"),
            ("frog", "Frog"),
            ("penguin", "Penguin"),
            ("sunrise", "Sunrise"),
        ]

        for expected in pictures {
            let avatar = BuiltInAvatar.stored(expected.id)
            #expect(avatar?.title == expected.title)
            #expect(avatar?.artwork == .picture("avatar-\(expected.id)"))
            #expect(avatar?.pictureName == "avatar-\(expected.id)")
            #expect(avatar?.systemImage == nil)
        }

        #expect(BuiltInAvatar.all.filter(\.isPicture).map(\.id) == pictures.map(\.id))
    }

    @Test
    func `the initials tile isn't a choice`() {
        #expect(BuiltInAvatar.stored("initials-jr") == nil)
        #expect(BuiltInAvatar.all.allSatisfy { $0.pictureName != "avatar-initials-jr" })
    }

    @Test
    func `the symbols come first, in their old order`() {
        #expect(BuiltInAvatar.all.prefix(8).map(\.id) == ["star", "moon", "flame", "leaf", "paw", "bolt", "crown", "game"])
    }

    @Test
    func `an empty or unknown stored id is no built-in avatar`() {
        #expect(BuiltInAvatar.stored("") == nil)
        #expect(BuiltInAvatar.stored("removed-avatar") == nil)
        #expect(BuiltInAvatar.stored("Fox") == nil)
    }

    // MARK: - Household profiles: the picture goes to Homestead

    @Test
    func `a newly chosen built-in avatar is a candidate for the server`() {
        #expect(HouseholdFormRules.avatarToSend(avatarID: "fox", savedAvatarID: "") == BuiltInAvatar.stored("fox"))
        #expect(HouseholdFormRules.avatarToSend(avatarID: "owl", savedAvatarID: "fox") == BuiltInAvatar.stored("owl"))
        // Symbols too (owner, 6 Dec).
        #expect(HouseholdFormRules.avatarToSend(avatarID: "star", savedAvatarID: "fox") == BuiltInAvatar.stored("star"))
        // A new profile has nothing saved.
        #expect(HouseholdFormRules.avatarToSend(avatarID: "fox", savedAvatarID: nil) == BuiltInAvatar.stored("fox"))
    }

    @Test
    func `an unchanged avatar or the letter sends nothing`() {
        // A rename or a PIN change sends the profile again: its picture isn't touched.
        #expect(HouseholdFormRules.avatarToSend(avatarID: "fox", savedAvatarID: "fox") == nil)
        #expect(HouseholdFormRules.avatarToSend(avatarID: "", savedAvatarID: "fox") == nil)
        #expect(HouseholdFormRules.avatarToSend(avatarID: "removed-avatar", savedAvatarID: "") == nil)
    }

    @Test
    func `the picture is sent as a PNG data URL`() {
        let url = HouseholdFormRules.pictureDataURL(png: Data([0x89, 0x50, 0x4E, 0x47]))

        #expect(url == "data:image/png;base64,iVBORw==")
    }

    @Test
    func `a picture avatar sends its background colour`() {
        #expect(HouseholdFormRules.avatarColor(BuiltInAvatar.stored("fox")) == "#FFE4B8")
    }

    @Test
    func `create and update carry the picture, and leave it out when there's none`() throws {
        let create = HouseholdFormRules.createFields(
            name: "Kids", avatarColor: "#FFE4B8", rating: nil, mainLimit: nil, libraries: .all,
            libraryList: [], pin: nil, masterPin: nil, profileImage: "data:image/png;base64,iVBORw=="
        )
        #expect(create.profileImage == "data:image/png;base64,iVBORw==")

        let update = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID, name: "Kids", avatarColor: "#FFE4B8", rating: nil, mainLimit: nil,
            libraries: .all, libraryList: [], pin: .keep, masterPin: nil, profileImage: "data:image/png;base64,iVBORw=="
        )
        #expect(update.profileImage == "data:image/png;base64,iVBORw==")

        // Homestead's /update reads a missing ProfileImage as "leave the picture as it is".
        let plain = HouseholdFormRules.updateFields(
            profileID: HouseholdFixtures.kidsID, name: "Kids", avatarColor: nil, rating: nil, mainLimit: nil,
            libraries: .all, libraryList: [], pin: .keep, masterPin: nil
        )
        let json = try #require(String(data: JSONEncoder().encode(plain), encoding: .utf8))
        #expect(plain.profileImage == nil)
        #expect(!json.contains("profileImage"))
    }

    @Test
    func `only Homestead's picture refusals are retried without the picture`() {
        #expect(HouseholdFormRules.isPictureRefusal(status: 400, message: "This server only allows pictures from the avatar library."))
        #expect(HouseholdFormRules.isPictureRefusal(status: 400, message: "That image is too large."))
        #expect(HouseholdFormRules.isPictureRefusal(status: 400, message: "That image could not be read."))
        #expect(HouseholdFormRules.isPictureRefusal(status: 400, message: "Not a supported image."))
        #expect(HouseholdFormRules.isPictureRefusal(status: 400, message: "\"That image is too large.\"\n"))

        // A wrong household PIN must never be sent twice.
        #expect(!HouseholdFormRules.isPictureRefusal(status: 400, message: "Invalid Master PIN code."))
        #expect(!HouseholdFormRules.isPictureRefusal(status: 400, message: nil))
        #expect(!HouseholdFormRules.isPictureRefusal(status: 429, message: "That image is too large."))
        #expect(!HouseholdFormRules.isPictureRefusal(status: nil, message: nil))
    }
}
