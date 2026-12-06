//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinServerAvatar.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Foundation
import Get
import JellyfinAPI
import Logging

/// A built-in avatar chosen in Starkfin also becomes the server's picture (owner, 6 Dec; NER-1080): a Jellyfin
/// account's user image, or a household profile's picture in Homestead. Only when the server has no picture, or has
/// one Starkfin uploaded (told apart by the SHA-256 of its original bytes, `ServerAvatarRules`); anyone else's picture
/// is never overwritten. Every failure is logged and nothing is shown: the choice on this device stands either way.
@MainActor
enum StarkfinServerAvatar {

    private static let logger = Logger.swiftfin()

    private static let timeout: TimeInterval = 15

    // MARK: - Starkfin's pictures

    /// SHA-256 → avatar id of server copies this device read back right after uploading, in case a server stores
    /// something other than the bytes it was sent.
    private static let recordedKey = "starkfinServerAvatarCopies"

    private static var recorded: [String: String] {
        UserDefaults.standard.dictionary(forKey: recordedKey) as? [String: String] ?? [:]
    }

    static var starkfinPictures: [String: String] {
        ServerAvatarRules.starkfinPictures(recorded: recorded)
    }

    private static func record(_ copy: Data, avatarID: String) {
        var copies = recorded
        copies[ServerAvatarRules.sha256(copy)] = avatarID
        UserDefaults.standard.set(copies, forKey: recordedKey)
    }

    private static func decide(_ avatar: BuiltInAvatar, server: ServerPicture, place: String) -> ServerAvatarDecision {
        let decision = ServerAvatarRules.decision(chosen: avatar, server: server, starkfinPictures: starkfinPictures)
        logger.info(
            "Built-in avatar and the server's picture",
            metadata: ["place": .string(place), "avatar": .string(avatar.id), "decision": .string("\(decision)")]
        )
        return decision
    }

    // MARK: - Household profiles (Homestead)

    /// The picture to send with `/update` for a household profile whose avatar is now `avatar`, as a data URL. `nil`
    /// to leave Homestead's picture as it is. Reads the profile's picture from a fresh `/list` first.
    static func householdPicture(
        for avatar: BuiltInAvatar?,
        profileID: String,
        client: HomesteadClient,
        serverURL: URL?
    ) async -> String? {
        guard let avatar else { return nil }

        let server = await householdServerPicture(profileID: profileID, client: client, serverURL: serverURL)
        guard decide(avatar, server: server, place: "household").sendsPicture else { return nil }

        return uploadDataURL(avatar)
    }

    /// The picture for a new household profile: it has none yet.
    static func newHouseholdPicture(for avatar: BuiltInAvatar?) -> String? {
        guard let avatar, decide(avatar, server: .none, place: "new household profile").sendsPicture else { return nil }

        return uploadDataURL(avatar)
    }

    /// After Homestead took `avatar`'s picture for the profile: records the hash of its copy.
    static func recordHouseholdCopy(of avatar: BuiltInAvatar, profileID: String, client: HomesteadClient, serverURL: URL?) async {
        guard let copy = await householdPictureBytes(profileID: profileID, client: client, serverURL: serverURL) else { return }

        record(copy, avatarID: avatar.id)
    }

    private static func uploadDataURL(_ avatar: BuiltInAvatar) -> String? {
        guard let png = BuiltInAvatarUpload.png(for: avatar) else {
            logger.error("A built-in avatar's upload is missing", metadata: ["avatar": .string(avatar.id)])
            return nil
        }

        return HouseholdFormRules.pictureDataURL(png: png)
    }

    private static func householdServerPicture(profileID: String, client: HomesteadClient, serverURL: URL?) async -> ServerPicture {
        do {
            let rows = try await client.list()
            guard let row = rows.first(where: { HouseholdRules.sameID($0.profileUserId, profileID) }) else {
                logger.error("A household profile is missing from the list: its picture is left alone")
                return .unreadable
            }
            guard let profileImage = row.profileImage, !profileImage.trimmingCharacters(in: .whitespaces).isEmpty else {
                return .none
            }
            guard let serverURL, let url = HouseholdAvatarRules.pictureURL(profileImage: profileImage, serverURL: serverURL) else {
                logger.error("A household profile's picture can't be read: it's left alone")
                return .unreadable
            }

            return try await .picture(sha256: ServerAvatarRules.sha256(download(url)))
        } catch {
            logger.error("Couldn't check a household profile's picture: it's left alone", metadata: ["error": .string("\(error)")])
            return .unreadable
        }
    }

    private static func householdPictureBytes(profileID: String, client: HomesteadClient, serverURL: URL?) async -> Data? {
        do {
            let rows = try await client.list()
            guard let profileImage = rows.first(where: { HouseholdRules.sameID($0.profileUserId, profileID) })?.profileImage,
                  let serverURL,
                  let url = HouseholdAvatarRules.pictureURL(profileImage: profileImage, serverURL: serverURL)
            else { return nil }

            return try await download(url)
        } catch {
            logger.error("Couldn't read back a household profile's picture", metadata: ["error": .string("\(error)")])
            return nil
        }
    }

    /// Homestead's picture route is anonymous; its original, not a thumbnail.
    private static func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200 ..< 300).contains(status) else {
            throw URLError(.badServerResponse)
        }

        return data
    }

    // MARK: - Jellyfin accounts

    /// Serial: a second choice waits for the first to finish with the server.
    private static var jellyfinChain: Task<Void, Never>?

    /// After My profile's avatar changed to `avatarID`: sets the signed-in account's Jellyfin user image. A household
    /// profile is left alone here: its picture is Homestead's, set from its page with the household PIN.
    static func setJellyfinPicture(avatarID: String, userSession: UserSession?) {
        guard let avatar = BuiltInAvatar.stored(avatarID), let userSession else { return }
        guard !userSession.user.starkfinIsHouseholdProfile else {
            logger.info("A household profile's own avatar stays on this device: its picture is Homestead's")
            return
        }

        let previous = jellyfinChain
        jellyfinChain = Task { @MainActor in
            await previous?.value
            await setJellyfinPicture(avatar, client: userSession.client)
        }
    }

    private static func setJellyfinPicture(_ avatar: BuiltInAvatar, client: JellyfinClient) async {
        let user: UserDto
        do {
            user = try await currentUser(client)
        } catch {
            logger.error("Couldn't check the account's picture: it's left alone", metadata: ["error": .string("\(error)")])
            return
        }
        guard let userID = user.id else { return }

        let server: ServerPicture
        if let tag = user.primaryImageTag {
            do {
                server = try await .picture(sha256: ServerAvatarRules.sha256(userImage(client, userID: userID, tag: tag)))
            } catch {
                logger.error("Couldn't download the account's picture: it's left alone", metadata: ["error": .string("\(error)")])
                server = .unreadable
            }
        } else {
            server = .none
        }

        guard decide(avatar, server: server, place: "jellyfin").sendsPicture,
              let png = BuiltInAvatarUpload.png(for: avatar)
        else { return }

        do {
            var request = Paths.postUserImage(userID: userID, png.base64EncodedData())
            request.headers = ["Content-Type": "image/png"]
            _ = try await client.send(request) { $0.timeoutInterval = timeout }
        } catch {
            logger.error("Couldn't set the account's picture", metadata: ["error": .string("\(error)")])
            return
        }

        // The server's copy, recorded in case it isn't the bytes it was sent.
        if let tag = try? await currentUser(client).primaryImageTag,
           let copy = try? await userImage(client, userID: userID, tag: tag)
        {
            record(copy, avatarID: avatar.id)
        }
        Notifications[.didChangeUserProfile].post(userID)
    }

    private static func currentUser(_ client: JellyfinClient) async throws -> UserDto {
        try await client.send(Paths.getCurrentUser) { $0.timeoutInterval = timeout }.value
    }

    /// The original: no size or format, so the server sends what it stored.
    private static func userImage(_ client: JellyfinClient, userID: String, tag: String) async throws -> Data {
        try await client.send(Paths.getUserImage(parameters: .init(userID: userID, tag: tag))) {
            $0.timeoutInterval = timeout
            $0.cachePolicy = .reloadIgnoringLocalCacheData
        }.value
    }
}
