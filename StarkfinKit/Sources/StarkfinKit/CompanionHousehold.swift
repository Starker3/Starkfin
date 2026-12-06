//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Where the TV list is read and where a command goes (iOS part 4 step B): Jellyfin's own session calls for this
/// profile's TVs, as in step A, or Homestead's household remote (`/plugins/homestead/remote/...`, Homestead 1.0.3)
/// for the TVs of the household's other profiles.
public enum CompanionRoute: Equatable, Sendable {
    case jellyfin
    case homestead
}

/// Whether this profile can use Homestead's household remote, as far as the phone knows.
public enum CompanionHouseholdAvailability: Equatable, Sendable {

    /// Not asked yet.
    case unknown
    /// Homestead's TV list answered.
    case available
    /// Homestead said no: it isn't installed or is older than 1.0.3 (404), this profile isn't a household's main
    /// account (403), or it can't read its own settings (400). Asked again `CompanionHouseholdRules.askAgainAfter`
    /// later.
    case unavailable(since: Date)
}

/// The household remote's rules on the phone (iOS part 4 step B; Homestead plan ruling H11).
public enum CompanionHouseholdRules {

    /// Ten minutes: a server that gains Homestead 1.0.3, or a profile that becomes a household's main account, is
    /// noticed without relaunching.
    public static let askAgainAfter: TimeInterval = 600

    /// Whether this read asks Homestead first.
    public static func asksHomestead(_ availability: CompanionHouseholdAvailability, now: Date) -> Bool {
        switch availability {
        case .unknown, .available:
            true
        case let .unavailable(since):
            // A `since` in the future (the clock moved back) is due: don't wait for the clock to catch up.
            since > now || now.timeIntervalSince(since) >= askAgainAfter
        }
    }

    /// After Homestead's TV list failed with `status` (`nil`: no answer). 404 (no Homestead 1.0.3), 403 (not a
    /// household main) or 400 (Homestead can't read its own settings): unavailable from `now`, and this read uses
    /// Jellyfin's own list instead. Anything else (no answer, 401, 429, a server error): a failed read that changes
    /// nothing, so a household TV isn't dropped, and its connection ended, because Homestead was slow once. Only the
    /// list read: a relay command's 400 stays "Couldn't reach".
    public static func afterFailure(
        status: Int?,
        was availability: CompanionHouseholdAvailability,
        now: Date
    ) -> (availability: CompanionHouseholdAvailability, fallsBack: Bool) {
        switch status {
        case 400, 403, 404:
            (.unavailable(since: now), true)
        default:
            (availability, false)
        }
    }

    /// The viewer for a list Homestead answered: the household is whoever Homestead listed. Homestead decided that on
    /// the server (only a household's main account gets the list, with only its own profiles' sessions); the phone's
    /// own rule still applies the rest (video, not this device, 12 hours).
    public static func viewer(_ viewer: CompanionViewer, householdSessions: [CompanionSession]) -> CompanionViewer {
        var viewer = viewer
        let own = normalised(viewer.userID)
        viewer.householdUserIDs = Set(householdSessions.compactMap(\.userID).filter { normalised($0) != own })
        return viewer
    }

    /// Jellyfin and Homestead may write the same Guid dashed or not, in either case.
    static func normalised(_ id: String) -> String {
        id.replacing("-", with: "").lowercased()
    }

    /// This profile's own TVs keep Jellyfin's calls, exactly as in step A; the household's other profiles' TVs go
    /// through Homestead.
    public static func route(for session: CompanionSession, viewer: CompanionViewer) -> CompanionRoute {
        // A session with no known owner never goes through Homestead.
        guard let owner = session.userID else { return .jellyfin }

        return normalised(owner) == normalised(viewer.userID) ? .jellyfin : .homestead
    }
}

public extension CompanionCopy {

    /// The empty TV list while Homestead lists the household's TVs (plan ruling B7).
    static let noHouseholdTVs = "No TVs found. Open Starkfin on the TV, signed in to this household."

    /// A Play Homestead refused because the TV's profile can't see the title (`X-Homestead-Refusal: profile-limits`,
    /// plan ruling B6). No full stop, as `unreachable(name:)`.
    static func profileCantPlay(name: String) -> String {
        "\(name)'s profile can't play that"
    }
}
