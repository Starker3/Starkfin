//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What a household profile's tile shows (NER-1082).
public enum HouseholdAvatarSource: Equatable, Sendable {

    /// The built-in avatar chosen for the profile on this device.
    case builtIn(BuiltInAvatar)
    /// The profile's picture in Homestead, with its initial until it loads (or if it can't).
    case picture(URL, initial: String)
    /// The profile's initial: it has no picture.
    case initial(String)
}

/// A household profile's artwork: the built-in avatar chosen on this device, else its picture in Homestead, else its
/// initial (NER-1082).
///
/// The picture is Homestead's, not the profile's Jellyfin user image: it's what the household chose in Homestead
/// (a library pick is copied to the profile), `/list` says whether there is one, so a profile without one is never
/// fetched, its `?v=` changes with the picture, and the route is anonymous, so it shows for profiles never opened
/// on this device.
public enum HouseholdAvatarRules {

    public static func source(builtInAvatarID: String, profileImage: String?, serverURL: URL?, name: String) -> HouseholdAvatarSource {
        if let builtIn = BuiltInAvatar.stored(builtInAvatarID) {
            return .builtIn(builtIn)
        }

        let initial = initial(of: name)

        if let serverURL, let url = pictureURL(profileImage: profileImage, serverURL: serverURL) {
            return .picture(url, initial: initial)
        }

        return .initial(initial)
    }

    /// The name's first letter, upper-cased; empty for an empty name.
    public static func initial(of name: String) -> String {
        name.first.map { String($0).uppercased() } ?? ""
    }

    /// Where to load Homestead's `ProfileImage` from: a server path (`/plugins/homestead/image/{id}?v=…`) on the
    /// server's address, keeping any path the server lives under, or an `http(s)` link as it is. `nil` without a
    /// picture, and for anything else (another scheme, a relative path, an unreadable value).
    public static func pictureURL(profileImage: String?, serverURL: URL) -> URL? {
        guard let value = profileImage?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }

        if value.hasPrefix("/") {
            // "//host/…" would name another host.
            guard !value.hasPrefix("//"),
                  var server = URLComponents(url: serverURL, resolvingAgainstBaseURL: false),
                  server.host != nil
            else { return nil }

            server.query = nil
            server.fragment = nil
            while server.path.hasSuffix("/") {
                server.path.removeLast()
            }

            guard let base = server.string else { return nil }

            return URL(string: base + value)
        }

        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host?.isEmpty == false
        else { return nil }

        return url
    }

    /// Homestead's colour behind the picture as 0xRRGGBB, from `#RRGGBB` (or without `#`). `nil` when it's
    /// transparent, not sent or unreadable: the tile's own surface shows.
    public static func pictureBackground(_ avatarColor: String?) -> UInt32? {
        guard var hex = avatarColor?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }

        if hex.hasPrefix("#") {
            hex.removeFirst()
        }

        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }

        return UInt32(hex, radix: 16)
    }
}

public extension HouseholdMember {

    /// Homestead's colour behind its picture, `nil` when it's transparent.
    var pictureBackground: String? {
        transparentAvatar ? nil : avatarColor
    }
}
