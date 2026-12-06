//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Who is choosing a TV: this device and the profile signed in on it (iOS part 4 spec §1).
public struct CompanionViewer: Equatable, Sendable {

    public var userID: String
    public var deviceID: String
    /// Step B (its own plan): the household's other profiles, whose TVs Homestead relays to. Empty in step A, so only
    /// this profile's own TVs are listed.
    public var householdUserIDs: Set<String>

    public init(userID: String, deviceID: String, householdUserIDs: Set<String> = []) {
        self.userID = userID
        self.deviceID = deviceID
        self.householdUserIDs = householdUserIDs
    }
}

/// The TVs this phone can play on and control (iOS part 4 spec §1): sessions that support remote control and can
/// play video, aren't this device, were active in the last 12 hours and belong to this profile (step B adds the
/// household's). One row per device, Starkfin's apps first, then by name (plan ruling P11).
public enum CompanionTargets {

    /// Twelve hours; also sent to Jellyfin as `activeWithinSeconds`. Only a bound against ghost sessions: Jellyfin
    /// reports `SupportsMediaControl` only while the TV app's socket is connected, and its last activity stands still
    /// while the app idles, so a shorter window dropped a TV left on its Home (Task 5's QA: after 10 minutes).
    public static let activeWithinSeconds = 43200

    public static func targets(from sessions: [CompanionSession], viewer: CompanionViewer, now: Date) -> [CompanionSession] {
        // Ids compared in one format: Homestead's and Jellyfin's may write the same Guid dashed or not, in either case
        // (step B).
        let users = Set(viewer.householdUserIDs.union([viewer.userID]).map(CompanionHouseholdRules.normalised))

        let eligible = sessions.filter { session in
            guard session.supportsMediaControl,
                  session.playableMediaTypes.contains("Video"),
                  session.deviceID != viewer.deviceID,
                  let userID = session.userID, users.contains(CompanionHouseholdRules.normalised(userID)),
                  let lastActivity = session.lastActivity
            else { return false }

            return now.timeIntervalSince(lastActivity) <= TimeInterval(activeWithinSeconds)
        }

        // A TV app that restarted can leave its old session listed for a while: keep the device's latest.
        var latest: [String: CompanionSession] = [:]
        for session in eligible {
            if let kept = latest[session.deviceID],
               (kept.lastActivity ?? .distantPast) >= (session.lastActivity ?? .distantPast)
            {
                continue
            }
            latest[session.deviceID] = session
        }

        return latest.values.sorted(by: isOrderedBefore)
    }

    /// Starkfin's apps: the Swift app ("Starkfin tvOS", "Starkfin iOS", "Starkfin iPadOS") and Starkfin-other
    /// ("Starkfin Tizen", "Starkfin webOS", "Starkfin Web"…).
    public static func isStarkfin(client: String) -> Bool {
        client.hasPrefix("Starkfin ")
    }

    /// The app's name: "Starkfin" for all of Starkfin's apps (people never see "Starkfin-other"), or another app's own
    /// client name.
    public static func appName(client: String) -> String {
        let client = client.trimmingCharacters(in: .whitespacesAndNewlines)

        if isStarkfin(client: client) {
            return "Starkfin"
        }
        return client.isEmpty ? "Jellyfin" : client
    }

    /// The TV's kind: "Apple TV" (Apple hides the real name), "Samsung TV", "LG TV", "iPhone", "iPad"; any other app's
    /// TV is named by Jellyfin's device name, or "TV" when it has none.
    public static func name(of session: CompanionSession) -> String {
        switch session.client.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "Starkfin tvOS": return "Apple TV"
        case "Starkfin Tizen": return "Samsung TV"
        case "Starkfin webOS": return "LG TV"
        case "Starkfin iOS": return "iPhone"
        case "Starkfin iPadOS": return "iPad"
        default:
            let name = session.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? "TV" : name
        }
    }

    /// A row's title: "Apple TV · Kids" (the kind and the profile signed in on it, when known). Apps that aren't
    /// Starkfin's add the app: "Attic · Kids · Jellyfin Web".
    public static func title(of session: CompanionSession, profiles: CompanionProfileNames = .none) -> String {
        var parts = [name(of: session)]
        if let profile = profiles.name(forUserID: session.userID) {
            parts.append(profile)
        }
        if !isStarkfin(client: session.client) {
            parts.append(appName(client: session.client))
        }
        return parts.joined(separator: HeroMetadataFormatter.separator)
    }

    /// What the TV is playing, on one line: "Severance · S1:E2 · Half Loop", "Dune · 2021". `nil` when nothing plays.
    public static func nowPlayingLine(of session: CompanionSession) -> String? {
        guard let item = session.nowPlaying else { return nil }

        let title = PlayerTitleFormatter.title(
            kind: item.kind,
            name: item.name,
            seriesName: item.seriesName,
            seasonNumber: item.seasonNumber,
            episodeNumber: item.episodeNumber,
            year: item.year
        )
        guard !title.title.isEmpty else { return nil }

        return ([title.title] + [title.subtitle].compactMap(\.self)).joined(separator: HeroMetadataFormatter.separator)
    }

    private static func isOrderedBefore(_ first: CompanionSession, _ second: CompanionSession) -> Bool {
        let firstIsStarkfin = isStarkfin(client: first.client)
        let secondIsStarkfin = isStarkfin(client: second.client)
        if firstIsStarkfin != secondIsStarkfin {
            return firstIsStarkfin
        }

        let order = name(of: first).localizedStandardCompare(name(of: second))
        if order != .orderedSame {
            return order == .orderedAscending
        }
        return first.deviceID < second.deviceID
    }
}

/// The profile names a TV's row can show, passed in as data: Homestead's household list (ids and names) and the
/// phone's own profile.
public struct CompanionProfileNames: Equatable, Sendable {

    public static let none = CompanionProfileNames()

    private var names: [String: String]
    private var ownUserID: String?
    private var ownName: String?

    public init(household: [String: String] = [:], ownUserID: String? = nil, ownName: String? = nil) {
        var names: [String: String] = [:]
        for (id, name) in household {
            names[CompanionHouseholdRules.normalised(id)] = name
        }
        self.names = names
        self.ownUserID = ownUserID
        self.ownName = ownName
    }

    /// The household list's name for the user, else the phone's own name when it is the phone's own user; else `nil`.
    public func name(forUserID userID: String?) -> String? {
        guard let userID else { return nil }

        let id = CompanionHouseholdRules.normalised(userID)
        if let name = names[id], !name.isEmpty {
            return name
        }
        if let ownUserID, CompanionHouseholdRules.normalised(ownUserID) == id, let ownName, !ownName.isEmpty {
            return ownName
        }
        return nil
    }
}
