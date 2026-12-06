//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import CryptoKit
import Foundation

/// The exact bytes Starkfin uploads as a server picture for each built-in avatar (owner, 6 Dec; NER-1080): the
/// cartoons' own PNGs, and the symbols drawn once by `Scripts/Starkfin/render-symbol-avatars.swift`. Shipped as files,
/// never drawn on the device, so every device uploads the same bytes and recognises Starkfin's pictures by hash.
public enum BuiltInAvatarUpload {

    /// `nil` only if the file is missing from the package.
    public static func png(for avatar: BuiltInAvatar) -> Data? {
        guard let url = Bundle.module.url(forResource: avatar.id, withExtension: "png", subdirectory: "AvatarUploads") else {
            return nil
        }

        return try? Data(contentsOf: url)
    }

    /// Every built-in avatar's upload, by SHA-256: the pictures Starkfin may replace.
    public static let starkfinPictures: [String: String] = {
        var pictures: [String: String] = [:]
        for avatar in BuiltInAvatar.all {
            if let png = png(for: avatar) {
                pictures[ServerAvatarRules.sha256(png)] = avatar.id
            }
        }
        return pictures
    }()
}

/// The server's picture for an account or a household profile, as Starkfin found it just before choosing.
public enum ServerPicture: Equatable, Sendable {

    /// No picture: a Jellyfin account without `PrimaryImageTag`, or a household profile without `ProfileImage`.
    case none
    /// The SHA-256 of the server's original picture, downloaded without resizing.
    case picture(sha256: String)
    /// It couldn't be downloaded or read.
    case unreadable
}

public enum ServerAvatarDecision: Equatable, Sendable {

    /// The server has no picture.
    case upload
    /// The server's picture is one Starkfin uploaded for another built-in avatar.
    case replace
    /// The server already has this avatar's picture.
    case alreadyThere
    /// Someone else's picture: never overwritten.
    case keep
    /// The check failed: the picture is left alone (and the failure logged).
    case unchecked
    /// No built-in avatar was chosen.
    case nothing

    public var sendsPicture: Bool {
        self == .upload || self == .replace
    }
}

/// Choosing a built-in avatar also sets the server's picture for that account or household profile, unless someone
/// else set the picture there (owner, 6 Dec). Starkfin's own pictures are told apart by the SHA-256 of their bytes,
/// which works across devices.
public enum ServerAvatarRules {

    /// - Parameter starkfinPictures: SHA-256 → avatar id for every picture Starkfin may replace
    ///   (`starkfinPictures(recorded:)`).
    public static func decision(
        chosen: BuiltInAvatar?,
        server: ServerPicture,
        starkfinPictures: [String: String]
    ) -> ServerAvatarDecision {
        guard let chosen else { return .nothing }

        switch server {
        case .none:
            return .upload
        case .unreadable:
            return .unchecked
        case let .picture(hash):
            guard let id = starkfinPictures[hash] else { return .keep }

            return id == chosen.id ? .alreadyThere : .replace
        }
    }

    /// The bundled uploads' hashes plus `recorded`: the hashes of server copies this device read back right after
    /// uploading, in case a server stores something other than the bytes it was sent. A bundled hash always wins.
    public static func starkfinPictures(recorded: [String: String]) -> [String: String] {
        recorded.merging(BuiltInAvatarUpload.starkfinPictures) { _, bundled in bundled }
    }

    /// Lower-case hex.
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
