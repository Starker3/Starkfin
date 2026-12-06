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

/// A built-in avatar chosen in Starkfin also becomes the server's picture, unless someone else set that picture
/// (owner, 6 Dec; NER-1080).
struct ServerAvatarTests {

    // MARK: - The bytes Starkfin uploads

    @Test
    func `every built-in avatar has a 512 px PNG to upload`() throws {
        for avatar in BuiltInAvatar.all {
            let png = try #require(BuiltInAvatarUpload.png(for: avatar), "\(avatar.id)")

            #expect(png.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), "\(avatar.id)")
            // IHDR: width and height, big-endian, at bytes 16 and 20.
            #expect(png[16 ..< 24] == Data([0, 0, 2, 0, 0, 0, 2, 0]), "\(avatar.id)")
        }
    }

    @Test
    func `the cartoons upload exactly the pictures the apps show`() throws {
        let catalogue = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../Shared/Resources/Assets.xcassets/StarkfinAvatars")

        for avatar in BuiltInAvatar.all {
            guard let name = avatar.pictureName else { continue }

            let shown = try Data(contentsOf: catalogue.appendingPathComponent("\(name).imageset/\(name).png"))
            #expect(BuiltInAvatarUpload.png(for: avatar) == shown, "\(avatar.id)")
        }
    }

    @Test
    func `every avatar's upload is told apart by its hash`() {
        let pictures = BuiltInAvatarUpload.starkfinPictures

        #expect(pictures.count == BuiltInAvatar.all.count)
        for avatar in BuiltInAvatar.all {
            let hash = BuiltInAvatarUpload.png(for: avatar).map(ServerAvatarRules.sha256)
            #expect(hash.flatMap { pictures[$0] } == avatar.id)
        }
    }

    @Test
    func `hashes are SHA-256 in lower-case hex`() {
        #expect(ServerAvatarRules.sha256(Data("abc".utf8))
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: - Upload, replace or leave

    private let pictures = BuiltInAvatarUpload.starkfinPictures

    private func hash(_ id: String) throws -> String {
        let avatar = try #require(BuiltInAvatar.stored(id))
        return try ServerAvatarRules.sha256(#require(BuiltInAvatarUpload.png(for: avatar)))
    }

    @Test
    func `no picture on the server: upload`() {
        #expect(ServerAvatarRules.decision(chosen: BuiltInAvatar.stored("owl"), server: .none, starkfinPictures: pictures) == .upload)
        #expect(ServerAvatarRules.decision(chosen: BuiltInAvatar.stored("star"), server: .none, starkfinPictures: pictures) == .upload)
    }

    @Test
    func `Starkfin's own picture: replace`() throws {
        let owl = try hash("owl")

        #expect(ServerAvatarRules
            .decision(chosen: BuiltInAvatar.stored("fox"), server: .picture(sha256: owl), starkfinPictures: pictures) == .replace)
        #expect(ServerAvatarRules
            .decision(chosen: BuiltInAvatar.stored("star"), server: .picture(sha256: owl), starkfinPictures: pictures) == .replace)
    }

    @Test
    func `the same avatar already there: nothing to send`() throws {
        let fox = try hash("fox")

        #expect(ServerAvatarRules
            .decision(chosen: BuiltInAvatar.stored("fox"), server: .picture(sha256: fox), starkfinPictures: pictures) == .alreadyThere)
    }

    @Test
    func `a server copy this device recorded after uploading counts as Starkfin's`() {
        // In case a server re-encodes what it's sent: the hash of its copy is recorded after the upload.
        var recorded = pictures
        recorded["0123abcd"] = "owl"

        #expect(ServerAvatarRules.decision(
            chosen: BuiltInAvatar.stored("fox"),
            server: .picture(sha256: "0123abcd"),
            starkfinPictures: recorded
        ) == .replace)
        #expect(ServerAvatarRules.decision(
            chosen: BuiltInAvatar.stored("owl"),
            server: .picture(sha256: "0123abcd"),
            starkfinPictures: recorded
        ) == .alreadyThere)
    }

    @Test
    func `anyone else's picture is never overwritten`() {
        #expect(ServerAvatarRules.decision(
            chosen: BuiltInAvatar.stored("fox"),
            server: .picture(sha256: "someone-elses"),
            starkfinPictures: pictures
        ) == .keep)
    }

    @Test
    func `a failed check leaves the picture alone`() {
        #expect(ServerAvatarRules
            .decision(chosen: BuiltInAvatar.stored("fox"), server: .unreadable, starkfinPictures: pictures) == .unchecked)
    }

    @Test
    func `no built-in avatar chosen: the server isn't touched`() {
        #expect(ServerAvatarRules.decision(chosen: nil, server: .none, starkfinPictures: pictures) == .nothing)
        #expect(ServerAvatarRules.decision(chosen: nil, server: .picture(sha256: "x"), starkfinPictures: pictures) == .nothing)
    }

    @Test
    func `only upload and replace send a picture`() {
        #expect(ServerAvatarDecision.upload.sendsPicture)
        #expect(ServerAvatarDecision.replace.sendsPicture)
        #expect(!ServerAvatarDecision.alreadyThere.sendsPicture)
        #expect(!ServerAvatarDecision.keep.sendsPicture)
        #expect(!ServerAvatarDecision.unchecked.sendsPicture)
        #expect(!ServerAvatarDecision.nothing.sendsPicture)
    }

    // MARK: - Recorded server copies

    @Test
    func `recorded server copies add to the bundled hashes and never replace them`() throws {
        let fox = try hash("fox")
        let merged = ServerAvatarRules.starkfinPictures(recorded: ["server-copy": "owl", fox: "owl"])

        #expect(merged["server-copy"] == "owl")
        #expect(merged[fox] == "fox")
    }
}
