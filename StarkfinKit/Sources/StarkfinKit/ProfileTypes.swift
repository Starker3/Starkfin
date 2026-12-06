//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// A profile's type on this TV (profile types spec). Stored on the device, separate from Jellyfin admin rights.
public enum ProfileType: String, CaseIterable, Codable, Identifiable, Sendable {

    /// All of Settings, and managing other profiles.
    case full
    /// Settings holds only My profile: their own subtitles, audio and avatar. Their PIN shows there, but is set
    /// by a Full profile (owner, 13 Nov evening).
    case restricted

    /// Adding a profile starts on Restricted.
    public static let `default`: ProfileType = .restricted

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .full: "Full"
        case .restricted: "Restricted"
        }
    }

    /// The one-line explanation beside the choice.
    public var summary: String {
        switch self {
        case .full: "Can change settings and manage other profiles."
        case .restricted: "Can only change their own subtitles, audio and avatar in Settings."
        }
    }

    /// Whether Settings has the app's settings and profile management, not only My profile.
    public var hasAppSettings: Bool {
        self == .full
    }
}

/// What the type rules know about one profile on this TV.
public struct ProfileSummary: Equatable, Sendable {

    public let id: String
    /// `nil` until it's migrated or chosen.
    public let type: ProfileType?
    /// Jellyfin's `Policy.IsAdministrator`, as stored with the profile.
    public let isAdministrator: Bool
    public let hasPin: Bool
    /// Just added: it chooses its type once signed in, instead of being migrated.
    public let isNew: Bool

    public init(id: String, type: ProfileType?, isAdministrator: Bool = false, hasPin: Bool = false, isNew: Bool = false) {
        self.id = id
        self.type = type
        self.isAdministrator = isAdministrator
        self.hasPin = hasPin
        self.isNew = isNew
    }
}

/// What a newly added profile sees once signed in.
public enum NewProfileStep: Equatable, Sendable {

    /// No other Full profile on this TV: this one is Full. Offers Set a PIN and Not now, or just Continue
    /// when it already has a PIN (set while signing in, review N4).
    case firstProfile(hasPin: Bool)
    /// A Full or Restricted choice, starting on Restricted. Full needs `approval`.
    case chooseType(approval: FullProfileApproval)
}

/// What another profile's page in Settings > Profiles offers for its PIN.
public enum ManagedPinAction: Equatable, Sendable {

    /// A 4-digit PIN, entered twice.
    case set
    /// The same, with no old PIN: the Full profile is trusted here.
    case change
    /// For a forgotten PIN.
    case reset
}

/// Who must approve adding a Full profile.
public enum FullProfileApproval: Equatable, Sendable {

    /// No Full profile has a PIN, so anyone can add one.
    case notNeeded
    /// One of these Full profiles enters its PIN, in profile order.
    case pin(approverIDs: [String])

    /// More than one approver: "Approve as…" comes before the PIN.
    public var needsApproverChoice: Bool {
        if case let .pin(approverIDs) = self {
            return approverIDs.count > 1
        }
        return false
    }
}

/// Profile type rules: migration, adding a profile, and protecting the last Full profile.
/// `profiles` is every profile on the TV in the order they were added.
public enum ProfileTypeRules {

    /// Markdown: "Full" is bold. With a PIN already set, it doesn't ask for one.
    public static func firstProfileMessage(hasPin: Bool) -> String {
        let intro = "This is the first profile on this Apple TV, so it's a **Full** profile. "
            + "It can change settings and manage other profiles."

        return hasPin
            ? "\(intro) Its PIN means only you can add Full profiles or change settings."
            : "\(intro) Set a PIN so only you can add Full profiles or change settings."
    }

    public static let noApprovalNotice = "Anyone can add a Full profile until a Full profile has a PIN."
    public static let noFullProfileTitle = "No Full profile yet"
    /// Markdown: "Full" and "Add profile" are bold.
    public static let noFullProfileNotice =
        "No profile on this Apple TV is a **Full** profile, so nobody can change settings or manage profiles. To set one up, go to Who's Watching and choose **Add profile**. Then either add a new profile, or sign in to your own profile again, and choose **Full**."
    public static let lastFullProfileNotice = "The last Full profile can't be made Restricted or deleted."

    // MARK: - Migration

    /// A profile from before profile types: admins are Full, everyone else Restricted.
    public static func migratedType(isAdministrator: Bool) -> ProfileType {
        isAdministrator ? .full : .restricted
    }

    /// The types to store for profiles that have none yet. New profiles are skipped: they choose.
    /// With no admin, nobody becomes Full: every profile sees `noFullProfileNotice` instead.
    public static func migration(_ profiles: [ProfileSummary]) -> [String: ProfileType] {
        var types: [String: ProfileType] = [:]
        for profile in profiles where profile.type == nil && !profile.isNew {
            types[profile.id] = migratedType(isAdministrator: profile.isAdministrator)
        }
        return types
    }

    // MARK: - Adding a profile

    /// The step for the new profile `id`. Other new profiles that haven't chosen yet don't count.
    /// The only profile on the TV is Full; with other profiles but none Full, anyone can choose Full.
    ///
    /// An approver is a Full profile with a PIN of its own: its PIN on this device (`hasPin`), or one in
    /// `ownPinIDs`, the profiles that have their own PIN (`HouseholdMainPinRules.asksOwnPin`). So a household
    /// main whose household PIN is on the server approves even before this device has a copy, since approving
    /// checks that PIN there (NER-1006). The new profile's own `hasPin` (the first-profile step) stays the PIN on
    /// this device.
    public static func newProfileStep(for id: String, in profiles: [ProfileSummary], ownPinIDs: Set<String>) -> NewProfileStep {
        let others = profiles.filter { $0.id != id && !$0.isNew }
        guard !others.isEmpty else {
            return .firstProfile(hasPin: profiles.first { $0.id == id }?.hasPin ?? false)
        }

        let approverIDs = others.filter { $0.type == .full && ($0.hasPin || ownPinIDs.contains($0.id)) }.map(\.id)
        return .chooseType(approval: approverIDs.isEmpty ? .notNeeded : .pin(approverIDs: approverIDs))
    }

    /// Whose settings become every profile's, the first time settings are made device-wide (NER-847): the
    /// last signed-in profile if it's Full, else the first Full profile. `nil` when no profile is Full.
    public static func deviceSettingsSource(lastSignedInID: String?, in profiles: [ProfileSummary]) -> String? {
        let full = profiles.filter { $0.type == .full }

        if let lastSignedInID, full.contains(where: { $0.id == lastSignedInID }) {
            return lastSignedInID
        }

        return full.first?.id
    }

    /// Signing in to a profile already on the TV (Add profile, then Sign in or Replace) lets a profile
    /// that isn't Full choose its type again, with the same approval as adding one.
    public static func offersTypeChoiceOnSignIn(storedType: ProfileType?) -> Bool {
        storedType != .full
    }

    // MARK: - No Full profile

    /// Shown once to each profile while no profile on the TV is Full.
    public static func showsNoFullProfileNotice(in profiles: [ProfileSummary], hasSeenNotice: Bool) -> Bool {
        !hasSeenNotice && !profiles.contains { $0.type == .full }
    }

    // MARK: - Managing profiles

    /// The only Full profile on the TV.
    public static func isLastFullProfile(_ id: String, in profiles: [ProfileSummary]) -> Bool {
        let fullIDs = profiles.filter { $0.type == .full }.map(\.id)
        return fullIDs == [id]
    }

    /// Whether `id` may become `type` from Settings > Profiles, changed by `currentUserID`. A profile
    /// can't change its own type, and the last Full profile can't become Restricted.
    public static func canChangeType(
        of id: String,
        to type: ProfileType,
        in profiles: [ProfileSummary],
        currentUserID: String?
    ) -> Bool {
        guard id != currentUserID else { return false }
        guard type == .restricted else { return true }

        return !isLastFullProfile(id, in: profiles)
    }

    /// One approver in "Approve as…": their username, plus their server's name and address.
    public struct Approver: Equatable, Sendable {
        public let username: String
        public let serverName: String?
        public let serverAddress: String?

        public init(username: String, serverName: String?, serverAddress: String?) {
            self.username = username
            self.serverName = serverName
            self.serverAddress = serverAddress
        }
    }

    /// The names shown in "Approve as…", in the same order, all different. Two Full profiles with the same
    /// username (on different servers) would look identical, so a shared username adds the server's name, or
    /// its address when the server names match too; anything still identical is numbered (NER-797, review N8).
    public static func approverLabels(_ approvers: [Approver]) -> [String] {
        let labels = approvers.map { approver in
            let sameName = approvers.filter { $0.username == approver.username }
            guard sameName.count > 1 else { return approver.username }

            if let serverName = approver.serverName, !serverName.isEmpty,
               sameName.count(where: { $0.serverName == serverName }) == 1
            {
                return "\(approver.username) (\(serverName))"
            }
            if let address = approver.serverAddress, !address.isEmpty {
                return "\(approver.username) (\(address))"
            }
            return approver.username
        }

        // Anything still identical (e.g. an address that matches another server's name) is numbered,
        // so every entry in the dialog can be told apart.
        // A number is only used when the result isn't already someone's label (e.g. a user called "Joe 1").
        var used = Set(labels.filter { label in labels.count(where: { $0 == label }) == 1 })
        return labels.map { label in
            guard labels.count(where: { $0 == label }) > 1 else { return label }

            var number = 1
            while used.contains("\(label) \(number)") {
                number += 1
            }
            let numbered = "\(label) \(number)"
            used.insert(numbered)
            return numbered
        }
    }

    /// Whether `currentUserID` may delete `id`: never itself, never the last Full profile.
    public static func canDelete(_ id: String, in profiles: [ProfileSummary], currentUserID: String?) -> Bool {
        id != currentUserID && !isLastFullProfile(id, in: profiles)
    }

    // MARK: - PINs (owner, 13 Nov evening)

    /// Only a Full profile sets, changes or removes its own PIN. A Restricted profile's PIN is set by a Full
    /// profile on its page, and a profile still choosing its type isn't Full yet. (The first profile on a
    /// TV sets one while it's being set up, `NewProfileStep.firstProfile`.)
    public static func canSetOwnPin(_ profile: ProfileSummary) -> Bool {
        profile.type == .full && !profile.isNew
    }

    /// Beside a Restricted profile's own PIN row, which only shows On or Off.
    public static let pinSetByFullProfileNote = "Set by a Full profile."

    /// A Restricted profile's PIN is set or changed on its page; any profile's PIN can be reset there. A
    /// Full profile sets its own PIN in its own settings.
    public static func managedPinActions(type: ProfileType?, hasPin: Bool) -> [ManagedPinAction] {
        switch (type, hasPin) {
        case (.restricted, false): [.set]
        case (.restricted, true): [.change, .reset]
        case (_, true): [.reset]
        case (_, false): []
        }
    }

    /// Reset PIN's confirmation, saying who can set the next PIN.
    public static func resetPinMessage(username: String, type: ProfileType?) -> String {
        switch type {
        case .restricted: "\(username) will no longer need a PIN. You can set a new one here."
        case .full: "\(username) will no longer need a PIN, and can set a new one in Settings."
        case nil: "\(username) will no longer need a PIN."
        }
    }
}
