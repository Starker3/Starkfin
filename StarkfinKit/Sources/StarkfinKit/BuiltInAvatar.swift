//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// A built-in Starkfin avatar: an SF Symbol on a solid colour (profile types spec, avatar ruling), or a flat cartoon
/// picture from the app's asset catalogue (NER-1080). The choice is stored on the device by `id`, and also becomes the
/// server's picture unless someone else set one there (`ServerAvatarRules`, `BuiltInAvatarUpload`).
public struct BuiltInAvatar: Equatable, Identifiable, Sendable {

    public enum Artwork: Equatable, Sendable {

        /// An SF Symbol, drawn in white on `color`.
        case symbol(String)
        /// A square picture in the asset catalogue, by name, clipped to the circle. `color` is its background.
        case picture(String)
    }

    /// Stored on the device: never change one.
    public let id: String
    public let title: String
    public let artwork: Artwork
    /// sRGB as 0xRRGGBB: a symbol's background, or a picture's own background colour (Homestead's `AvatarColor`).
    public let color: UInt32

    public init(id: String, title: String, artwork: Artwork, color: UInt32) {
        self.id = id
        self.title = title
        self.artwork = artwork
        self.color = color
    }

    /// The SF Symbol's name; `nil` for a picture.
    public var systemImage: String? {
        if case let .symbol(name) = artwork {
            name
        } else {
            nil
        }
    }

    /// The picture's asset name; `nil` for a symbol.
    public var pictureName: String? {
        if case let .picture(name) = artwork {
            name
        } else {
            nil
        }
    }

    public var isPicture: Bool {
        pictureName != nil
    }

    public static let all: [BuiltInAvatar] = [
        symbol("star", "Star", "star.fill", 0x5A54D6),
        symbol("moon", "Moon", "moon.stars.fill", 0x2F5D9E),
        symbol("flame", "Flame", "flame.fill", 0xC2410C),
        symbol("leaf", "Leaf", "leaf.fill", 0x299A5D),
        symbol("paw", "Paw", "pawprint.fill", 0x8B5E34),
        symbol("bolt", "Bolt", "bolt.fill", 0xB45309),
        symbol("crown", "Crown", "crown.fill", 0x9D3D8C),
        symbol("game", "Game", "gamecontroller.fill", 0x0E7490),
        // NER-1080. The colour is each picture's background.
        picture("fox", "Fox", 0xFFE4B8),
        picture("bear", "Bear", 0xC9E7F7),
        picture("owl", "Owl", 0x4D5A8B),
        picture("cat", "Cat", 0xFFD3DA),
        picture("rabbit", "Rabbit", 0xD1EED2),
        picture("panda", "Panda", 0xDAF2E7),
        picture("frog", "Frog", 0xFFEEAF),
        picture("penguin", "Penguin", 0xBCDFFF),
        picture("sunrise", "Sunrise", 0xFFB98A),
    ]

    /// The avatar stored as `id`. `nil` for an empty or unknown id: the Jellyfin picture.
    public static func stored(_ id: String) -> BuiltInAvatar? {
        all.first { $0.id == id }
    }

    private static func symbol(_ id: String, _ title: String, _ systemImage: String, _ color: UInt32) -> BuiltInAvatar {
        BuiltInAvatar(id: id, title: title, artwork: .symbol(systemImage), color: color)
    }

    /// Asset `avatar-<id>` in both apps' asset catalogues.
    private static func picture(_ id: String, _ title: String, _ color: UInt32) -> BuiltInAvatar {
        BuiltInAvatar(id: id, title: title, artwork: .picture("avatar-\(id)"), color: color)
    }
}
