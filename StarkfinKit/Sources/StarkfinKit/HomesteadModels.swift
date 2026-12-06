//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// Homestead ("Homestead for Jellyfin", our build of the profiles plugin) responses and request bodies, reduced
// to the fields Starkfin uses (household profiles spec). Homestead answers in PascalCase although its docs
// show camelCase, so every response goes through `HomesteadJSON`, which reads either.

/// Where Homestead's API lives. Only Homestead is supported: the routes from before the rename are never called.
public enum HomesteadAPI {

    /// Every route is this plus its name, such as `list` or `verify-pin`.
    public static let basePath = "/plugins/homestead/"
    /// Names the reason for a refusal, such as a wrong PIN.
    public static let refusalHeader = "X-Homestead-Refusal"
}

/// One row of `GET /plugins/homestead/list`: the main account, then its profiles.
public struct HomesteadProfileRow: Decodable, Equatable, Sendable {

    public var profileUserId: String
    public var profileName: String
    public var avatarColor: String?
    /// Don't paint `avatarColor` behind the picture. `false` when absent.
    public var transparentAvatar: Bool
    /// The profile's picture in Homestead (NER-1082): `/plugins/homestead/image/{id}?v=…`, an `http(s)` link, or
    /// `nil` (left out) when it has none. A picture from Homestead's avatar library is copied here too.
    public var profileImage: String?
    /// A PIN is asked for before `/switch`, now.
    public var requiresPin: Bool
    /// A PIN is set, whether or not it's asked for now.
    public var hasPin: Bool
    /// Homestead skips this profile's PIN on the server's local network, `/verify-pin` included. `false`
    /// when absent.
    public var bypassPinOnLocalNetwork: Bool
    public var isMaster: Bool
    /// A Jellyfin administrator account. Never treated as a household main (D15). Setting it states it.
    public var isAdministrator: Bool {
        didSet {
            isAdministratorStated = isAdministrator
        }
    }

    /// `IsAdministrator` as sent, `nil` when the row doesn't say. Only an explicit answer updates an account's
    /// stored administrator flag (`HouseholdRules.isAdministrator(after:)`).
    public var isAdministratorStated: Bool?
    /// Starkfin build: whether `/switch` would open this tile for the caller. `nil` from other builds.
    public var canOpen: Bool?
    public var masterUserId: String?
    /// The main account's own view only: the libraries the profile was given.
    public var enabledFolders: [String]?
    /// The main account's own view only: the profile follows the main account's libraries.
    public var allLibraries: Bool?

    public init(
        profileUserId: String,
        profileName: String,
        avatarColor: String? = nil,
        transparentAvatar: Bool = false,
        profileImage: String? = nil,
        requiresPin: Bool = false,
        hasPin: Bool = false,
        bypassPinOnLocalNetwork: Bool = false,
        isMaster: Bool = false,
        isAdministrator: Bool? = nil,
        canOpen: Bool? = true,
        masterUserId: String? = nil,
        enabledFolders: [String]? = nil,
        allLibraries: Bool? = nil
    ) {
        self.profileUserId = profileUserId
        self.profileName = profileName
        self.avatarColor = avatarColor
        self.transparentAvatar = transparentAvatar
        self.profileImage = profileImage
        self.requiresPin = requiresPin
        self.hasPin = hasPin
        self.bypassPinOnLocalNetwork = bypassPinOnLocalNetwork
        self.isMaster = isMaster
        self.isAdministrator = isAdministrator ?? false
        self.isAdministratorStated = isAdministrator
        self.canOpen = canOpen
        self.masterUserId = masterUserId
        self.enabledFolders = enabledFolders
        self.allLibraries = allLibraries
    }

    private enum CodingKeys: String, CodingKey {
        case profileUserId
        case profileName
        case avatarColor
        case transparentAvatar
        case profileImage
        case requiresPin
        case hasPin
        case bypassPinOnLocalNetwork
        case isMaster
        case isAdministrator
        case canOpen
        case masterUserId
        case enabledFolders
        case allLibraries
    }

    /// Only the id is required, so a missing key never breaks the list.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.profileUserId = try container.decode(String.self, forKey: .profileUserId)
        self.profileName = try container.decodeIfPresent(String.self, forKey: .profileName) ?? ""
        self.avatarColor = try container.decodeIfPresent(String.self, forKey: .avatarColor)
        self.transparentAvatar = try container.decodeIfPresent(Bool.self, forKey: .transparentAvatar) ?? false
        self.profileImage = try container.decodeIfPresent(String.self, forKey: .profileImage)
        self.hasPin = try container.decodeIfPresent(Bool.self, forKey: .hasPin) ?? false
        // Without RequiresPin, ask for the PIN that exists.
        self.requiresPin = try container.decodeIfPresent(Bool.self, forKey: .requiresPin) ?? hasPin
        self.bypassPinOnLocalNetwork = try container.decodeIfPresent(Bool.self, forKey: .bypassPinOnLocalNetwork) ?? false
        self.isMaster = try container.decodeIfPresent(Bool.self, forKey: .isMaster) ?? false
        self.isAdministratorStated = try container.decodeIfPresent(Bool.self, forKey: .isAdministrator)
        self.isAdministrator = isAdministratorStated ?? false
        self.canOpen = try container.decodeIfPresent(Bool.self, forKey: .canOpen)
        self.masterUserId = try container.decodeIfPresent(String.self, forKey: .masterUserId)
        self.enabledFolders = try container.decodeIfPresent([String].self, forKey: .enabledFolders)
        self.allLibraries = try container.decodeIfPresent(Bool.self, forKey: .allLibraries)
    }
}

/// `GET /plugins/homestead/ratings`: the server's country's ratings, one per age.
public struct HomesteadRatings: Decodable, Equatable, Sendable {

    public var country: String?
    public var ratings: [HomesteadRating]

    public init(country: String?, ratings: [HomesteadRating]) {
        self.country = country
        self.ratings = ratings
    }
}

public struct HomesteadRating: Decodable, Equatable, Sendable {

    /// Sent as `maxParentalRating`.
    public var score: Int
    public var labels: [String]

    public init(score: Int, labels: [String]) {
        self.score = score
        self.labels = labels
    }
}

/// `GET /plugins/homestead/libraries`: the libraries the main account can give a profile.
public struct HomesteadLibrary: Decodable, Equatable, Identifiable, Sendable {

    public var id: String
    public var name: String
    public var collectionType: String?

    public init(id: String, name: String, collectionType: String? = nil) {
        self.id = id
        self.name = name
        self.collectionType = collectionType
    }
}

/// `POST /plugins/homestead/switch`: a fresh sign-in for the profile.
public struct HomesteadSwitchResult: Decodable, Equatable, Sendable {

    public var activeProfileToken: String
    public var jellyfinUserId: String

    public init(activeProfileToken: String, jellyfinUserId: String) {
        self.activeProfileToken = activeProfileToken
        self.jellyfinUserId = jellyfinUserId
    }
}

/// `POST /plugins/homestead/create`.
public struct HomesteadCreateResult: Decodable, Equatable, Sendable {

    public var profileUserId: String
    public var profileName: String?

    public init(profileUserId: String, profileName: String?) {
        self.profileUserId = profileUserId
        self.profileName = profileName
    }
}

/// `/switch` and `/verify-pin`.
public struct HomesteadPinRequest: Encodable, Equatable, Sendable {

    public var profileId: String
    public var pin: String?

    public init(profileId: String, pin: String?) {
        self.profileId = profileId
        self.pin = pin
    }
}

/// `/delete`.
public struct HomesteadDeleteRequest: Encodable, Equatable, Sendable {

    public var profileId: String
    public var masterPin: String?

    public init(profileId: String, masterPin: String?) {
        self.profileId = profileId
        self.masterPin = masterPin
    }
}

/// `/create` and `/update`. A `nil` field is left out. Homestead's `/update` resets a left-out `avatarColor`,
/// `maxParentalRating` and `enabledFolders`, so updates always send them (plan D3); a left-out `pin` keeps
/// the PIN and `""` clears it.
public struct HomesteadProfileFields: Encodable, Equatable, Sendable {

    /// `/update` only.
    public var profileId: String?
    public var profileName: String
    public var pin: String?
    public var avatarColor: String?
    /// A rating score as text, such as "13". Left out: no limit of its own.
    public var maxParentalRating: String?
    /// Left out: every library the main account has.
    public var enabledFolders: [String]?
    public var masterPin: String?
    /// A new picture for the profile, as a `data:image/png;base64,…` URL (NER-1080). Left out: the picture stays as
    /// it is.
    public var profileImage: String?

    public init(
        profileId: String? = nil,
        profileName: String,
        pin: String? = nil,
        avatarColor: String? = nil,
        maxParentalRating: String? = nil,
        enabledFolders: [String]? = nil,
        masterPin: String? = nil,
        profileImage: String? = nil
    ) {
        self.profileId = profileId
        self.profileName = profileName
        self.pin = pin
        self.avatarColor = avatarColor
        self.maxParentalRating = maxParentalRating
        self.enabledFolders = enabledFolders
        self.masterPin = masterPin
        self.profileImage = profileImage
    }
}

/// One decoder for every Homestead response, in the app and in tests. Keys match whatever their first
/// letter's case: `ProfileUserId` and `profileUserId` both read `profileUserId`.
public enum HomesteadJSON {

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { codingPath in
            HomesteadCodingKey(camelCasing: codingPath.last?.stringValue ?? "")
        }
        return try decoder.decode(type, from: data)
    }
}

private struct HomesteadCodingKey: CodingKey {

    let stringValue: String

    var intValue: Int? {
        nil
    }

    init(camelCasing key: String) {
        self.stringValue = key.prefix(1).lowercased() + key.dropFirst()
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }
}
