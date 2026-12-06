//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A deep link, `<scheme>://<serverID>/<userID>/<kind>/<id>`. The scheme is `starkfin`, or upstream's
/// `swiftfin` and `jellyfin`; the user ID picks the profile that signs in.
///
/// `starkfin://<serverID>/<userID>/play/<itemID>` plays the item as that profile
/// (Home Assistant voice playback); `item` opens its page.
public struct DeepLinkComponents: Equatable, Sendable {

    public enum Kind: String, Equatable, Sendable {

        case item
        /// Accepted as upstream does, and opened like `item`.
        case library
        case play
    }

    public let serverID: String
    public let userID: String
    public let kind: Kind
    public let id: String

    public init?(_ string: String) {
        guard let match = string.wholeMatch(
            of: /^(?<scheme>starkfin|swiftfin|jellyfin):\/\/(?<serverID>[A-Za-z0-9-]+)\/(?<userID>[A-Za-z0-9-]+)\/(?<kind>item|library|play)\/(?<id>[A-Za-z0-9-]+)\/?$/
        ),
              let kind = Kind(rawValue: String(match.output.kind))
        else { return nil }

        self.serverID = String(match.output.serverID)
        self.userID = String(match.output.userID)
        self.kind = kind
        self.id = String(match.output.id)
    }
}

/// A link waits (`UserSessionManager.pendingDeepLink`) until its profile's sidebar app takes it. Only the
/// profile it names may: another profile, or Who's Watching, drops it (review S2).
public enum PendingDeepLink {

    /// Whether the link names the signed-in profile (`nil` when nobody is signed in). User ids are compared
    /// with `HouseholdRules.sameID` (P20), as the household link branch admits them.
    public static func belongs(linkServerID: String, linkUserID: String, toServerID serverID: String?, userID: String?) -> Bool {
        guard let userID else { return false }

        return linkServerID == serverID && HouseholdRules.sameID(linkUserID, userID)
    }
}
