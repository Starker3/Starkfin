//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A main account or one of its profiles, as `/list` last described it. Cached on the TV per main account.
public struct HouseholdMember: Codable, Equatable, Identifiable, Sendable {

    public var id: String
    public var name: String
    public var requiresPin: Bool
    public var hasPin: Bool
    /// Homestead skips this profile's PIN on the server's local network, `/verify-pin` included, so it's
    /// never a way out of the lock (Part 2 review I1).
    public var bypassPinOnLocalNetwork: Bool
    public var avatarColor: String?
    /// Don't paint `avatarColor` behind the picture.
    public var transparentAvatar: Bool
    /// Homestead's `ProfileImage` as `/list` sent it, `nil` without a picture (NER-1082).
    public var profileImage: String?
    /// The main account's own view only.
    public var enabledFolders: [String]?
    /// The main account's own view only: follows the main account's libraries.
    public var allLibraries: Bool

    public init(
        id: String,
        name: String,
        requiresPin: Bool = false,
        hasPin: Bool = false,
        bypassPinOnLocalNetwork: Bool = false,
        avatarColor: String? = nil,
        transparentAvatar: Bool = false,
        profileImage: String? = nil,
        enabledFolders: [String]? = nil,
        allLibraries: Bool = true
    ) {
        self.id = id
        self.name = name
        self.requiresPin = requiresPin
        self.hasPin = hasPin
        self.bypassPinOnLocalNetwork = bypassPinOnLocalNetwork
        self.avatarColor = avatarColor
        self.transparentAvatar = transparentAvatar
        self.profileImage = profileImage
        self.enabledFolders = enabledFolders
        self.allLibraries = allLibraries
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case requiresPin
        case hasPin
        case bypassPinOnLocalNetwork
        case avatarColor
        case transparentAvatar
        case profileImage
        case enabledFolders
        case allLibraries
    }

    /// A record stored before `bypassPinOnLocalNetwork` was kept still reads, with it off. One stored before
    /// pictures were kept (NER-1082) reads without one until the next refresh.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.requiresPin = try container.decode(Bool.self, forKey: .requiresPin)
        self.hasPin = try container.decode(Bool.self, forKey: .hasPin)
        self.bypassPinOnLocalNetwork = try container.decodeIfPresent(Bool.self, forKey: .bypassPinOnLocalNetwork) ?? false
        self.avatarColor = try container.decodeIfPresent(String.self, forKey: .avatarColor)
        self.transparentAvatar = try container.decodeIfPresent(Bool.self, forKey: .transparentAvatar) ?? false
        self.profileImage = try container.decodeIfPresent(String.self, forKey: .profileImage)
        self.enabledFolders = try container.decodeIfPresent([String].self, forKey: .enabledFolders)
        self.allLibraries = try container.decode(Bool.self, forKey: .allLibraries)
    }

    public init(row: HomesteadProfileRow) {
        self.init(
            id: row.profileUserId,
            name: row.profileName,
            requiresPin: row.requiresPin,
            hasPin: row.hasPin,
            bypassPinOnLocalNetwork: row.bypassPinOnLocalNetwork,
            avatarColor: row.avatarColor,
            transparentAvatar: row.transparentAvatar,
            profileImage: row.profileImage,
            enabledFolders: row.enabledFolders,
            allLibraries: row.allLibraries ?? true
        )
    }
}

/// What this TV knows about one signed-in account's household (spec 3). Stored per account.
public struct HouseholdRecord: Codable, Equatable, Sendable {

    public enum Homestead: String, Codable, Sendable {
        /// `/list` answered 200.
        case present
        /// `/list` answered 404: no Homestead. Nothing shows.
        case absent
    }

    public var homestead: Homestead
    /// `/list` or `/switch` answered 401, or the sign-in isn't on this TV: its profiles can't be opened until
    /// the main account signs in again.
    public var mainSignInRefused: Bool
    /// The account's own row, when it's a main account.
    public var main: HouseholdMember?
    /// Its profiles, in Homestead's order.
    public var profiles: [HouseholdMember]

    public init(homestead: Homestead, mainSignInRefused: Bool = false, main: HouseholdMember?, profiles: [HouseholdMember]) {
        self.homestead = homestead
        self.mainSignInRefused = mainSignInRefused
        self.main = main
        self.profiles = profiles
    }

    private enum CodingKeys: String, CodingKey {
        case homestead
        case mainSignInRefused
        case main
        case profiles
        /// The key a record stored before the plugin's rename (15 Nov) used for `homestead`.
        case legacyPluginKey = "bonfire"
    }

    /// A record stored before the rename still reads, so a TV keeps its households until the next refresh.
    /// It's written back under the new key.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.homestead = try container.decodeIfPresent(Homestead.self, forKey: .homestead)
            ?? container.decode(Homestead.self, forKey: .legacyPluginKey)
        self.mainSignInRefused = try container.decode(Bool.self, forKey: .mainSignInRefused)
        self.main = try container.decodeIfPresent(HouseholdMember.self, forKey: .main)
        self.profiles = try container.decode([HouseholdMember].self, forKey: .profiles)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        try container.encode(homestead, forKey: .homestead)
        try container.encode(mainSignInRefused, forKey: .mainSignInRefused)
        try container.encodeIfPresent(main, forKey: .main)
        try container.encode(profiles, forKey: .profiles)
    }

    /// A household main account on this TV: Homestead is there and it has profiles.
    public var isHousehold: Bool {
        homestead == .present && main != nil && !profiles.isEmpty
    }

    /// Can manage a household from Settings (spec 6): Homestead is there and this account is a main account.
    public var canManage: Bool {
        homestead == .present && main != nil
    }

    /// Its profiles show, but only as unavailable.
    public var needsSignInAgain: Bool {
        isHousehold && mainSignInRefused
    }
}

/// How a `/list` call ended.
public enum HouseholdListOutcome: Equatable, Sendable {

    case rows([HomesteadProfileRow])
    case status(Int)
    /// No answer: a timeout, no network or a cancelled request.
    case unreachable
}

/// Why opening a household profile failed (spec 4).
public enum HouseholdOpenFailure: Equatable, Sendable {

    case wrongPin
    /// Opened without a PIN, but the server asked for one: it was set on another device since the list was
    /// cached. The PIN is asked for and `/switch` tried once more.
    case pinNeeded
    case tooManyPins
    /// The main account must sign in again.
    case mainSignInRefused
    case cannotOpenHere
    case profileGone
    /// Homestead's own sentence (its 400 bodies are written for the user).
    case message(String)
    case unreachable
}

public enum HouseholdRules {

    // MARK: - Ids

    /// Jellyfin ids arrive with and without dashes, in either case.
    public static func normalizedID(_ id: String) -> String {
        id.replacing("-", with: "").lowercased()
    }

    public static func sameID(_ a: String, _ b: String) -> Bool {
        normalizedID(a) == normalizedID(b)
    }

    // MARK: - Finding out whether Homestead is there (spec 3)

    /// The record after a `/list` call made with `accountID`'s sign-in.
    /// - 200: this account's own row (`IsMaster`) and the profiles it can open.
    /// - 404: no Homestead. The profiles are kept, but nothing shows.
    /// - 401: the sign-in was refused; the profiles show as unavailable.
    /// - Anything else, or no answer: the cache stays as it was.
    /// Whether the account counts as a Jellyfin administrator after its `/list` answer (owner, 16 Nov). Its own
    /// main row is the server's current word, so an account made non-admin (or admin) on the server follows it
    /// here before it next signs in. Without that row, a row that doesn't say, or without an answer, the stored
    /// flag stands.
    public static func isAdministrator(after outcome: HouseholdListOutcome, accountID: String, cached: Bool) -> Bool {
        guard case let .rows(rows) = outcome,
              let mainRow = rows.first(where: { $0.isMaster && sameID($0.profileUserId, accountID) })
        else { return cached }

        return mainRow.isAdministratorStated ?? cached
    }

    public static func record(after outcome: HouseholdListOutcome, accountID: String, previous: HouseholdRecord?) -> HouseholdRecord? {
        switch outcome {
        case let .rows(rows):
            guard let mainRow = rows.first(where: { $0.isMaster && sameID($0.profileUserId, accountID) }),
                  !mainRow.isAdministrator
            else {
                // A household profile's own sign-in, another account's list or an administrator (D15): never a main account here.
                return HouseholdRecord(homestead: .present, main: nil, profiles: [])
            }

            let profiles = rows.filter { row in
                !row.isMaster
                    && (row.canOpen ?? true)
                    && (row.masterUserId.map { sameID($0, accountID) } ?? true)
            }
            return HouseholdRecord(
                homestead: .present,
                main: HouseholdMember(row: mainRow),
                profiles: profiles.map(HouseholdMember.init(row:))
            )

        case .status(404):
            return HouseholdRecord(homestead: .absent, main: previous?.main, profiles: previous?.profiles ?? [])

        case .status(401):
            guard var previous else { return nil }

            previous.mainSignInRefused = true
            return previous

        case .status, .unreachable:
            return previous
        }
    }

    // MARK: - Opening (spec 4)

    /// A refused `/switch`. A 400 is a wrong PIN only when a PIN was sent and the body is about a PIN (plan D5).
    /// Without a PIN, a 400 about a PIN means one was set on another device: it's asked for (`pinNeeded`).
    public static func openFailure(status: Int?, refusal: String?, body: String?, sentPin: Bool) -> HouseholdOpenFailure {
        guard let status else { return .unreachable }

        let text = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        switch status {
        case 400:
            if sentPin, text.isEmpty || text.localizedCaseInsensitiveContains("PIN") {
                return .wrongPin
            }
            if !sentPin, text.localizedCaseInsensitiveContains("PIN") {
                return .pinNeeded
            }
            return text.isEmpty ? .cannotOpenHere : .message(text)

        case 401:
            return .mainSignInRefused

        case 403:
            // `main-account-required`, `other-household` and `links-disabled` all read the same here.
            return .cannotOpenHere

        case 404:
            return .profileGone

        case 429:
            return .tooManyPins

        default:
            return .cannotOpenHere
        }
    }

    /// `/switch` answered 401. Homestead says that both when the main account's sign-in is refused and when the
    /// profile isn't in its household any more (deleted on another device), so `/list` with the same sign-in
    /// tells them apart. Only a refused list means the main account must sign in again.
    public static func refusedSwitch(profileID: String, mainID: String, list: HouseholdListOutcome) -> HouseholdOpenFailure {
        switch list {
        case .status(401):
            return .mainSignInRefused

        case .rows:
            guard let record = record(after: list, accountID: mainID, previous: nil), record.main != nil else {
                return .cannotOpenHere
            }

            // Still listed: the sign-in is fine and the profile is there, so it's refused for another reason.
            return record.profiles.contains { sameID($0.id, profileID) } ? .cannotOpenHere : .profileGone

        case .status(404):
            return .cannotOpenHere

        case .status, .unreachable:
            return .unreachable
        }
    }
}

/// Household PINs live on the server and are exactly 4 digits (owner, 15 Nov): Homestead 1.7.5.103 takes no
/// other length (F6), and a new one is `PinLength.default`. The entry submits on its 4th digit.
public enum HouseholdPinRules {

    public static let length = PinLength.four.rawValue

    public static func isValid(_ pin: String) -> Bool {
        pin.count == length && pin.allSatisfy(PinRules.isDigit)
    }

    /// The entry submits by itself on its 4th digit.
    public static func submitsOnDigit(_ entry: String) -> Bool {
        isValid(entry)
    }
}

/// Household copy (spec 4, 4a, 7). Plain sentences, sentence case.
public enum HouseholdCopy {

    public static let tooManyPins = "Too many wrong PINs. Try again later."
    public static let cannotOpenHere = "This profile can't be opened here."
    public static let profileGone = "This profile isn't in the household any more."
    public static let unreachable = "Couldn't reach the server. Try again."

    public static func signInAgain(main: String) -> String {
        "Sign in to \(main) again to use these profiles."
    }

    public static func pinPrompt(name: String) -> String {
        "Enter \(name)'s PIN"
    }

    /// Replaces Delete on a household profile's tile (spec 7).
    public static func manageFromMain(main: String) -> String {
        "Manage household profiles from \(main)'s Settings."
    }

    /// Removing a main account from this TV names the profiles that go with it. `nil` with none.
    public static func removeMainMessage(main: String, profileNames: [String]) -> String? {
        guard !profileNames.isEmpty else { return nil }

        let profiles = profileNames.count == 1
            ? "Its household profile \(profileNames[0]) goes too."
            : "Its household profiles \(list(profileNames)) go too."
        return "Remove \(main) from this Apple TV? \(profiles) Nothing is deleted on the server."
    }

    /// "Kids", "Kids and Teen", "Kids, Teen and Tween".
    public static func list(_ names: [String]) -> String {
        guard let last = names.last else { return "" }
        guard names.count > 1 else { return last }

        return "\(names.dropLast().joined(separator: ", ")) and \(last)"
    }
}

// MARK: - Who's Watching (spec 4)

/// A profile stored on this TV, for the tile rules.
public struct StoredProfile: Equatable, Sendable {

    public let id: String
    /// Set on a household profile opened on this TV.
    public let householdMainID: String?

    public init(id: String, householdMainID: String?) {
        self.id = id
        self.householdMainID = householdMainID
    }
}

/// A household profile's tile. It shows whether or not the profile has been opened on this TV.
public struct HouseholdTile: Equatable, Identifiable, Sendable {

    public let profileID: String
    public let mainID: String
    public let name: String
    /// The PIN badge; the PIN is asked for before `/switch`.
    public let needsPin: Bool
    /// `false` while the main account must sign in again.
    public let isAvailable: Bool
    /// Homestead's `ProfileImage`, `nil` without a picture (NER-1082). `HouseholdAvatarRules` reads it.
    public let profileImage: String?
    /// Homestead's colour behind the picture, `nil` when it's transparent or not sent.
    public let pictureBackground: String?

    public var id: String {
        profileID
    }

    public init(
        profileID: String,
        mainID: String,
        name: String,
        needsPin: Bool,
        isAvailable: Bool,
        profileImage: String? = nil,
        pictureBackground: String? = nil
    ) {
        self.profileID = profileID
        self.mainID = mainID
        self.name = name
        self.needsPin = needsPin
        self.isAvailable = isAvailable
        self.profileImage = profileImage
        self.pictureBackground = pictureBackground
    }
}

public enum WhosWatchingTile: Equatable, Identifiable, Sendable {

    /// An ordinary profile or a main account, opened with its stored sign-in as today.
    case stored(id: String)
    /// A household profile, opened only through `/switch`.
    case household(HouseholdTile)

    public var id: String {
        switch self {
        case let .stored(id): id
        case let .household(tile): "household-\(tile.profileID)"
        }
    }
}

public extension HouseholdRules {

    /// Who's Watching's tiles: the stored profiles in their order, each household main account followed by
    /// its profiles. Stored household profiles are drawn from their household's list, never on their own, so
    /// without Homestead or without their main account they don't show. With no household this is `stored`.
    static func tiles(stored: [StoredProfile], records: [String: HouseholdRecord]) -> [WhosWatchingTile] {
        var tiles: [WhosWatchingTile] = []

        for profile in stored where profile.householdMainID == nil {
            tiles.append(.stored(id: profile.id))

            guard let record = records.first(where: { sameID($0.key, profile.id) })?.value, record.isHousehold else { continue }

            for member in record.profiles {
                tiles.append(.household(HouseholdTile(
                    profileID: member.id,
                    mainID: profile.id,
                    name: member.name,
                    needsPin: member.requiresPin,
                    isAvailable: !record.mainSignInRefused,
                    profileImage: member.profileImage,
                    pictureBackground: member.pictureBackground
                )))
            }
        }

        return tiles
    }

    /// Stored profiles of `mainID`'s household that a fresh list no longer has: deleted on another device
    /// (plan D6). Only a fresh, accepted list counts, and only a main account's: an administrator's or a
    /// profile's own list has no main (D15) and never removes anything.
    static func orphanedProfiles(mainID: String, record: HouseholdRecord?, stored: [StoredProfile]) -> [String] {
        guard let record, record.homestead == .present, !record.mainSignInRefused, record.main != nil else { return [] }

        return stored
            .filter { profile in
                guard let householdMainID = profile.householdMainID, sameID(householdMainID, mainID) else { return false }

                return !record.profiles.contains { sameID($0.id, profile.id) }
            }
            .map(\.id)
    }

    /// Stored household profiles whose name changed on the server, as id → new name (plan D1).
    static func renamedProfiles(record: HouseholdRecord, stored: [StoredProfile], storedNames: [String: String]) -> [String: String] {
        var renamed: [String: String] = [:]

        for profile in stored where profile.householdMainID != nil {
            guard let member = record.profiles.first(where: { sameID($0.id, profile.id) }),
                  !member.name.isEmpty,
                  storedNames[profile.id] != member.name
            else { continue }

            renamed[profile.id] = member.name
        }

        return renamed
    }
}
