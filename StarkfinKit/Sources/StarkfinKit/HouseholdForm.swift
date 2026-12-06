//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One age limit in the profile form. `score` is sent as `maxParentalRating`; `nil` is "No limit".
public struct RatingOption: Equatable, Identifiable, Sendable {

    public let score: Int?
    public let title: String

    public var id: String {
        score.map(String.init) ?? "none"
    }

    public init(score: Int?, title: String) {
        self.score = score
        self.title = title
    }
}

/// A profile's libraries: all of the main account's (including ones added later), or a choice.
public enum LibraryChoice: Equatable, Sendable {

    case all
    case only(Set<String>)
}

/// What an update does to a household profile's PIN.
public enum PinChange: Equatable, Sendable {

    case keep
    case set(String)
    case remove

    /// Homestead's `pin`: left out keeps it, `""` clears it.
    var field: String? {
        switch self {
        case .keep: nil
        case let .set(pin): pin
        case .remove: ""
        }
    }
}

/// How the main account's PIN is asked for before Homestead's `masterPin` (spec 4a, plan D4).
public enum MainPinStep: Equatable, Sendable {

    /// No PIN anywhere: nothing to ask.
    case none
    /// This TV has it: checked here under the wrong-PIN limit, then sent.
    case local
    /// Only Homestead has it: asked for and left to Homestead to check.
    case serverOnly
}

/// One account, for Who's Watching's Add profile choice.
public struct HouseholdAddInput: Equatable, Sendable {

    public let mainID: String
    public let mainName: String
    public let record: HouseholdRecord
    public let mainHasLocalPin: Bool
    /// Its type on this TV; `nil` while it's still choosing. Only a Full account manages a household here.
    public let mainType: ProfileType?

    public init(mainID: String, mainName: String, record: HouseholdRecord, mainHasLocalPin: Bool, mainType: ProfileType?) {
        self.mainID = mainID
        self.mainName = mainName
        self.record = record
        self.mainHasLocalPin = mainHasLocalPin
        self.mainType = mainType
    }

    /// Offered "New profile for {main}": a household main with profiles, whatever its type here, as before; or
    /// (owner, 16 Nov) a main account with no profiles yet that's Full on this TV, so a household can get its first
    /// profile here. `canManage` needs Homestead's own main row, which an administrator never has (D15).
    public var canAddProfile: Bool {
        record.isHousehold || (record.canManage && mainType == .full)
    }
}

/// Add profile's choices on Who's Watching (spec 4a).
public enum AddProfileChoice: Equatable, Identifiable, Sendable {

    case newHouseholdProfile(mainID: String, mainName: String, isAvailable: Bool)
    case signIn

    public var id: String {
        switch self {
        case let .newHouseholdProfile(mainID, _, _): "household-\(mainID)"
        case .signIn: "sign-in"
        }
    }

    public var title: String {
        switch self {
        case let .newHouseholdProfile(_, mainName, isAvailable):
            isAvailable ? HouseholdCopy.newProfileFor(main: mainName) : HouseholdCopy.signInAgainFirst(main: mainName)
        case .signIn:
            HouseholdCopy.signInToAnother
        }
    }
}

/// The household profile form and its updates (spec 4a, 6).
public enum HouseholdFormRules {

    // MARK: - Age limit

    public static let noLimitTitle = "No limit"

    /// The first three options, whatever the server's country (owner, 16 Nov): Jellyfin's scores for the US
    /// ratings most films carry. A country list can't tell PG from PG-13 (New Zealand puts PG at 13).
    public static let fixedRatingOptions = [
        RatingOption(score: 0, title: "Up to G"),
        RatingOption(score: 10, title: "Up to PG"),
        RatingOption(score: 13, title: "Up to PG-13"),
    ]

    /// With no server list at all, after the fixed three: "Up to age 16" and "Up to age 18".
    static let fallbackRatings = [HomesteadRating(score: 16, labels: []), HomesteadRating(score: 18, labels: [])]

    /// "Up to RP16 / M": every label the server's country gives that age.
    public static func ratingTitle(_ rating: HomesteadRating) -> String {
        rating.labels.isEmpty ? "Up to age \(rating.score)" : "Up to \(rating.labels.joined(separator: " / "))"
    }

    /// Up to G, PG and PG-13, then the server's own ratings above 13, lowest first (owner, 16 Nov), never above
    /// the main account's own limit. The server's groups at 13 and below aren't listed. A `current` limit that
    /// isn't an option is kept as "Up to age N". "No limit" comes last, only when the main account has none.
    public static func ratingOptions(_ ratings: [HomesteadRating], mainLimit: Int?, current: Int?) -> [RatingOption] {
        let highest = fixedRatingOptions.compactMap(\.score).max() ?? 0
        let rest = (ratings.isEmpty ? fallbackRatings : ratings)
            .filter { $0.score > highest }
            .sorted { $0.score < $1.score }
            .map { RatingOption(score: $0.score, title: ratingTitle($0)) }

        var options = (fixedRatingOptions + rest).filter { option in
            guard let score = option.score, let mainLimit else { return true }

            return score <= mainLimit
        }

        if let current, mainLimit.map({ current <= $0 }) ?? true, !options.contains(where: { $0.score == current }) {
            options.append(RatingOption(score: current, title: "Up to age \(current)"))
            options.sort { ($0.score ?? .max) < ($1.score ?? .max) }
        }

        if mainLimit == nil {
            options.append(RatingOption(score: nil, title: noLimitTitle))
        }

        return options
    }

    /// A new profile starts on the lowest limit, the safest (plan D10).
    public static func defaultRating(_ options: [RatingOption]) -> Int? {
        options.first?.score
    }

    public static func ratingTitle(for score: Int?, in options: [RatingOption]) -> String {
        if let option = options.first(where: { $0.score == score }) {
            return option.title
        }
        return score.map { "Up to age \($0)" } ?? noLimitTitle
    }

    // MARK: - Libraries

    public static func libraryChoice(for member: HouseholdMember) -> LibraryChoice {
        member.allLibraries ? .all : .only(Set(member.enabledFolders ?? []))
    }

    /// Homestead's `enabledFolders`: `nil` for all, else the chosen ids in the server's order.
    public static func enabledFolders(_ choice: LibraryChoice, libraries: [HomesteadLibrary]) -> [String]? {
        switch choice {
        case .all: nil
        case let .only(ids): libraries.map(\.id).filter { id in ids.contains { HouseholdRules.sameID($0, id) } }
        }
    }

    public static func librariesTitle(_ choice: LibraryChoice, libraries: [HomesteadLibrary]) -> String {
        switch choice {
        case .all:
            return "All"
        case let .only(ids):
            let names = libraries.filter { library in ids.contains { HouseholdRules.sameID($0, library.id) } }.map(\.name)
            return names.isEmpty ? "None" : HouseholdCopy.list(names)
        }
    }

    /// Turning one library on or off. From All, every other library stays on.
    public static func toggling(_ libraryID: String, in choice: LibraryChoice, libraries: [HomesteadLibrary]) -> LibraryChoice {
        var ids: Set<String> = switch choice {
        case .all: Set(libraries.map(\.id))
        case let .only(chosen): chosen
        }

        if let existing = ids.first(where: { HouseholdRules.sameID($0, libraryID) }) {
            ids.remove(existing)
        } else {
            ids.insert(libraryID)
        }
        return .only(ids)
    }

    // MARK: - Fields

    /// The built-in avatar's colour as Homestead's hex (plan D11). `nil` for the letter avatar.
    public static func avatarColor(_ avatar: BuiltInAvatar?) -> String? {
        avatar.map { String(format: "#%06X", $0.color) }
    }

    /// The built-in avatar whose picture may go to Homestead as the profile's own (NER-1080), so every device shows
    /// it: one newly chosen, symbol or cartoon. `nil` when the avatar didn't change (a rename or a PIN change sends the
    /// profile again and leaves its picture alone) and for the letter. `ServerAvatarRules` then decides whether the
    /// server's picture may be replaced.
    /// - Parameter savedAvatarID: What the profile had; `nil` for a new profile.
    public static func avatarToSend(avatarID: String, savedAvatarID: String?) -> BuiltInAvatar? {
        guard avatarID != savedAvatarID else { return nil }

        return BuiltInAvatar.stored(avatarID)
    }

    /// Homestead takes a picture as a data URL.
    public static func pictureDataURL(png: Data) -> String {
        "data:image/png;base64," + png.base64EncodedString()
    }

    /// Homestead's answers when it won't take a picture (a server that only allows its own avatar library, or one
    /// it can't read). It refuses before changing anything, so the rest is sent again without it.
    static let pictureRefusals: Set<String> = [
        "This server only allows pictures from the avatar library.",
        "That image is too large.",
        "That image could not be read.",
        "Not a supported image.",
    ]

    /// Homestead refused the picture and nothing else. Never true for a wrong household PIN, which must not be sent
    /// twice.
    public static func isPictureRefusal(status: Int?, message: String?) -> Bool {
        guard status == 400, var text = message?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }

        // The same sentence as a JSON string, should the server answer in JSON.
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
            text = String(text.dropFirst().dropLast())
        }
        return pictureRefusals.contains(text)
    }

    public static func trimmedName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A limited main account's profiles are never above it, and never "no limit" (Homestead reads a left-out
    /// limit as none).
    public static func clampedRating(_ rating: Int?, mainLimit: Int?) -> Int? {
        guard let mainLimit else { return rating }

        return min(rating ?? mainLimit, mainLimit)
    }

    public static func createFields(
        name: String,
        avatarColor: String?,
        rating: Int?,
        mainLimit: Int?,
        libraries: LibraryChoice,
        libraryList: [HomesteadLibrary],
        pin: String?,
        masterPin: String?,
        profileImage: String? = nil
    ) -> HomesteadProfileFields {
        HomesteadProfileFields(
            profileName: name,
            pin: pin,
            avatarColor: avatarColor,
            maxParentalRating: clampedRating(rating, mainLimit: mainLimit).map(String.init),
            enabledFolders: enabledFolders(libraries, libraries: libraryList),
            masterPin: masterPin,
            profileImage: profileImage
        )
    }

    /// Homestead's `/update` resets what it isn't sent, so every update sends the profile's current name,
    /// colour, limit and libraries (plan D3).
    public static func updateFields(
        profileID: String,
        name: String,
        avatarColor: String?,
        rating: Int?,
        mainLimit: Int?,
        libraries: LibraryChoice,
        libraryList: [HomesteadLibrary],
        pin: PinChange,
        masterPin: String?,
        profileImage: String? = nil
    ) -> HomesteadProfileFields {
        HomesteadProfileFields(
            profileId: profileID,
            profileName: name,
            pin: pin.field,
            avatarColor: avatarColor,
            maxParentalRating: clampedRating(rating, mainLimit: mainLimit).map(String.init),
            enabledFolders: enabledFolders(libraries, libraries: libraryList),
            masterPin: masterPin,
            profileImage: profileImage
        )
    }

    // MARK: - Profile type (final review I2)

    /// The types a new household profile can have, Restricted first. Full only when the main account is Full on
    /// this TV: its PIN counts as a Full profile's approval only then (spec 4a). A main account still choosing
    /// its type isn't Full yet.
    public static func typeOptions(main: ProfileSummary?) -> [ProfileType] {
        guard let main, main.type == .full, !main.isNew else { return [.restricted] }

        return [.restricted, .full]
    }

    /// The type a new profile is created with: the choice, unless it isn't offered.
    public static func allowedType(_ chosen: ProfileType, options: [ProfileType]) -> ProfileType {
        options.contains(chosen) ? chosen : .restricted
    }

    // MARK: - The main account's PIN

    public static func mainPinStep(localPin: String?, serverHasPin: Bool) -> MainPinStep {
        if let localPin, !localPin.isEmpty {
            return .local
        }
        return serverHasPin ? .serverOnly : .none
    }

    // MARK: - Add profile on Who's Watching (spec 4a)

    /// One "New profile for {main}" per Full main account on this TV, including one with no profiles yet, so a
    /// household can get its first profile here (owner, 16 Nov); then "Sign in to another account". `nil`
    /// with none (or no Homestead): Add profile goes straight to the sign-in, as today.
    public static func addProfileChoices(_ inputs: [HouseholdAddInput]) -> [AddProfileChoice]? {
        let households = inputs.filter(\.canAddProfile)
        guard !households.isEmpty else { return nil }

        return households.map {
            .newHouseholdProfile(mainID: $0.mainID, mainName: $0.mainName, isAvailable: !$0.record.mainSignInRefused)
        } + [.signIn]
    }

    /// "Adding a profile to {main} sets a household PIN first." for each account offered a new profile with no
    /// PIN here or on Homestead (a household needs one, owner, 15 Nov).
    public static func addProfileHints(_ inputs: [HouseholdAddInput]) -> [String] {
        inputs
            .filter { $0.canAddProfile && !$0.mainHasLocalPin && !($0.record.main?.hasPin ?? false) }
            .map { HouseholdCopy.setPinHint(main: $0.mainName) }
    }

    // MARK: - Errors

    /// A refused create, update or delete. Homestead's 400 bodies are sentences for the user, except a wrong
    /// main PIN, which is reworded.
    public static func manageFailure(status: Int?, body: String?, mainName: String) -> String {
        guard let status else { return HouseholdCopy.unreachable }

        switch status {
        case 400:
            let text = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.localizedCaseInsensitiveContains("master pin") {
                return HouseholdCopy.wrongMainPin(main: mainName)
            }
            return text.isEmpty ? HouseholdCopy.saveFailed : text

        case 401:
            return "\(HouseholdCopy.signInAgainFirst(main: mainName))."

        case 404:
            return HouseholdCopy.profileGone

        case 429:
            return HouseholdCopy.tooManyPins

        default:
            return HouseholdCopy.saveFailed
        }
    }
}

public extension HouseholdCopy {

    static let sectionTitle = "Household profiles"
    static let addProfile = "Add profile"
    static let signInToAnother = "Sign in to another account"
    static let saveFailed = "Couldn't save the change. Try again."
    static let loadFailed = "Couldn't load this profile's settings."
    static let enterName = "Enter a name for the profile."
    static let deleteProfile = "Delete profile"
    /// The new-profile form's type footer when only Restricted is offered (final review I2).
    static let onlyFullMakesFull = "Only a Full profile can make a Full profile."

    /// Settings > Profiles > Household profiles. With no profiles yet, it explains the feature (spec 6).
    static func sectionFooter(main: String) -> String {
        "Household profiles use \(main)'s sign-in. Each has its own watch history, and you set its age limit. You can also add them from Who's Watching."
    }

    /// Homestead blocks unrated items for every profile limited below 18 (owner, 16 Nov). Only shown with
    /// Homestead, which the age limit always has.
    static let unratedFooter = "Limits below R18 also hide anything without a rating."

    /// The age limit section's footer: one line each.
    static func ageLimitFooter(main: String) -> String {
        "Never above \(main)'s own limit.\n\(unratedFooter)"
    }

    static func newProfileFor(main: String) -> String {
        "New profile for \(main)"
    }

    static func setPinHint(main: String) -> String {
        "Adding a profile to \(main) sets a household PIN first."
    }

    static func signInAgainFirst(main: String) -> String {
        "Sign in to \(main) again first"
    }

    static func mainPinToAdd(main: String) -> String {
        "Enter \(main)'s household PIN to add a profile"
    }

    static func mainPinToChange(main: String) -> String {
        "Enter \(main)'s household PIN to change household profiles"
    }

    static func wrongMainPin(main: String) -> String {
        "That isn't \(main)'s household PIN."
    }

    static func deleteTitle(name: String) -> String {
        "Delete \(name)?"
    }

    static func deleteMessage(name: String) -> String {
        "This deletes \(name) and its watch history on the server, on every device. It can't be undone."
    }
}
