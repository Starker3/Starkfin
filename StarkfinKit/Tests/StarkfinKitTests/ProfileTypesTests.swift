//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct ProfileTypesTests {

    // MARK: - ProfileType

    @Test
    func `adding a profile starts on Restricted`() {
        #expect(ProfileType.default == .restricted)
    }

    @Test
    func `only Full profiles have the app's settings`() {
        #expect(ProfileType.full.hasAppSettings)
        #expect(!ProfileType.restricted.hasAppSettings)
    }

    @Test
    func `titles and one-line explanations`() {
        #expect(ProfileType.allCases.map(\.title) == ["Full", "Restricted"])
        for type in ProfileType.allCases {
            #expect(!type.summary.isEmpty)
            #expect(!type.summary.contains("\n"))
        }
    }

    @Test
    func `a Restricted profile's summary doesn't offer its own PIN`() {
        #expect(ProfileType.restricted.summary == "Can only change their own subtitles, audio and avatar in Settings.")
    }

    @Test
    func `stored as its raw value`() {
        #expect(ProfileType(rawValue: "full") == .full)
        #expect(ProfileType(rawValue: "restricted") == .restricted)
        #expect(ProfileType(rawValue: "") == nil)
    }

    // MARK: - Migration

    @Test
    func `admins migrate to Full, everyone else to Restricted`() {
        #expect(ProfileTypeRules.migratedType(isAdministrator: true) == .full)
        #expect(ProfileTypeRules.migratedType(isAdministrator: false) == .restricted)
    }

    @Test
    func `migration types only profiles without a type`() {
        let profiles = [
            ProfileSummary(id: "admin", type: nil, isAdministrator: true),
            ProfileSummary(id: "kid", type: nil, isAdministrator: false),
            ProfileSummary(id: "chosen", type: .restricted, isAdministrator: true),
        ]

        #expect(ProfileTypeRules.migration(profiles) == ["admin": .full, "kid": .restricted])
    }

    @Test
    func `a stored type never changes with the server role`() {
        let profiles = [
            ProfileSummary(id: "was-admin", type: .full, isAdministrator: false),
            ProfileSummary(id: "now-admin", type: .restricted, isAdministrator: true),
        ]

        #expect(ProfileTypeRules.migration(profiles).isEmpty)
    }

    @Test
    func `new profiles choose instead of migrating`() {
        let profiles = [
            ProfileSummary(id: "admin", type: .full, isAdministrator: true),
            ProfileSummary(id: "new", type: nil, isAdministrator: true, isNew: true),
        ]

        #expect(ProfileTypeRules.migration(profiles).isEmpty)
    }

    @Test
    func `with no admin, nobody becomes Full`() {
        let profiles = [
            ProfileSummary(id: "first", type: nil),
            ProfileSummary(id: "second", type: nil),
        ]

        #expect(ProfileTypeRules.migration(profiles) == ["first": .restricted, "second": .restricted])
    }

    @Test
    func `an existing Full profile keeps the rest Restricted`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full),
            ProfileSummary(id: "kid", type: nil),
        ]

        #expect(ProfileTypeRules.migration(profiles) == ["kid": .restricted])
    }

    // MARK: - Adding a profile

    @Test
    func `the first profile on the TV is Full`() {
        let profiles = [ProfileSummary(id: "new", type: nil, isNew: true)]

        #expect(ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: []) == .firstProfile(hasPin: false))
    }

    /// Review N4: a PIN chosen while signing in isn't asked for again.
    @Test
    func `the first profile knows it already has a PIN`() {
        let profiles = [ProfileSummary(id: "new", type: nil, hasPin: true, isNew: true)]

        #expect(ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: []) == .firstProfile(hasPin: true))
    }

    @Test
    func `the first-profile message only asks for a PIN when there's none`() {
        let withoutPin = ProfileTypeRules.firstProfileMessage(hasPin: false)
        let withPin = ProfileTypeRules.firstProfileMessage(hasPin: true)

        #expect(withoutPin.hasSuffix("Set a PIN so only you can add Full profiles or change settings."))
        #expect(withPin.hasSuffix("Its PIN means only you can add Full profiles or change settings."))
        #expect(!withPin.contains("Set a PIN"))
    }

    @Test
    func `other profiles but none Full: the new one chooses, with no approval`() {
        let profiles = [
            ProfileSummary(id: "kid", type: .restricted, hasPin: true),
            ProfileSummary(id: "new", type: .restricted, isNew: true),
        ]

        #expect(ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: []) == .chooseType(approval: .notNeeded))
    }

    @Test
    func `other new profiles don't stop the first profile being Full`() {
        let profiles = [
            ProfileSummary(id: "pending", type: nil, isNew: true),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        #expect(ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: []) == .firstProfile(hasPin: false))
    }

    // MARK: - No Full profile

    @Test
    func `the no-Full notice shows while no profile is Full, once per profile`() {
        let noFull = [
            ProfileSummary(id: "kid", type: .restricted),
            ProfileSummary(id: "parent", type: .restricted),
        ]
        let withFull = [
            ProfileSummary(id: "kid", type: .restricted),
            ProfileSummary(id: "parent", type: .full),
        ]

        #expect(ProfileTypeRules.showsNoFullProfileNotice(in: noFull, hasSeenNotice: false))
        #expect(!ProfileTypeRules.showsNoFullProfileNotice(in: noFull, hasSeenNotice: true))
        #expect(!ProfileTypeRules.showsNoFullProfileNotice(in: withFull, hasSeenNotice: false))
    }

    @Test
    func `signing in again offers the type choice to profiles that aren't Full`() {
        #expect(ProfileTypeRules.offersTypeChoiceOnSignIn(storedType: nil))
        #expect(ProfileTypeRules.offersTypeChoiceOnSignIn(storedType: .restricted))
        #expect(!ProfileTypeRules.offersTypeChoiceOnSignIn(storedType: .full))
    }

    @Test
    func `no Full profile with a PIN: anyone can add a Full profile`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full, hasPin: false),
            ProfileSummary(id: "kid", type: .restricted, hasPin: true),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        let step = ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: [])
        #expect(step == .chooseType(approval: .notNeeded))
    }

    @Test
    func `one Full profile with a PIN approves`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full, hasPin: true),
            ProfileSummary(id: "other", type: .full, hasPin: false),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        let step = ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: [])
        #expect(step == .chooseType(approval: .pin(approverIDs: ["parent"])))
        #expect(!FullProfileApproval.pin(approverIDs: ["parent"]).needsApproverChoice)
    }

    @Test
    func `several Full profiles with PINs: choose who approves first`() {
        let profiles = [
            ProfileSummary(id: "mum", type: .full, hasPin: true),
            ProfileSummary(id: "dad", type: .full, hasPin: true),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        let step = ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: [])
        #expect(step == .chooseType(approval: .pin(approverIDs: ["mum", "dad"])))
        #expect(FullProfileApproval.pin(approverIDs: ["mum", "dad"]).needsApproverChoice)
        #expect(!FullProfileApproval.notNeeded.needsApproverChoice)
    }

    @Test
    func `the new profile never approves itself`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full, hasPin: false),
            ProfileSummary(id: "new", type: .full, hasPin: true, isNew: true),
        ]

        let step = ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: [])
        #expect(step == .chooseType(approval: .notNeeded))
    }

    // MARK: - Approval by a household PIN on the server (NER-1006)

    private let main = HouseholdFixtures.mainID

    /// The staging household: the main account has a household PIN on the server.
    private func household() throws -> HouseholdRecord {
        let rows = try HomesteadJSON.decode([HomesteadProfileRow].self, from: HouseholdFixtures.list)
        return try #require(HouseholdRules.record(after: .rows(rows), accountID: main, previous: nil))
    }

    /// The app's `starkfinHasOwnPin` for an account: `asksOwnPin`, else its PIN on this device.
    private func ownPinIDs(
        _ profiles: [ProfileSummary],
        records: [String: HouseholdRecord],
        localPins: Set<String> = []
    ) -> Set<String> {
        Set(profiles.map(\.id).filter { id in
            let hasLocalPin = localPins.contains(id)
            return HouseholdMainPinRules.asksOwnPin(
                record: records[id],
                isAdministrator: profiles.first { $0.id == id }?.isAdministrator ?? false,
                isHouseholdProfile: false,
                hasLocalPin: hasLocalPin
            ) ?? hasLocalPin
        })
    }

    /// The ticket's case: the household main is the only Full profile and this device has no copy of its PIN.
    /// Someone signing in another account must be approved with the household PIN, not let through.
    @Test
    func `a household main whose PIN is only on the server approves a new Full profile`() throws {
        let profiles = [
            ProfileSummary(id: main, type: .full, hasPin: false),
            ProfileSummary(id: "teen-own-account", type: .restricted, isNew: true),
        ]
        let ownPins = try ownPinIDs(profiles, records: [main: household()])

        let step = ProfileTypeRules.newProfileStep(for: "teen-own-account", in: profiles, ownPinIDs: ownPins)
        #expect(step == .chooseType(approval: .pin(approverIDs: [main])))
    }

    /// With LAN bypass the server takes any digits, so its PIN can't approve: as before, nothing is asked.
    @Test
    func `a household main skipped on the local network approves only with a PIN on this device`() throws {
        var bypass = try household()
        bypass.main?.bypassPinOnLocalNetwork = true
        let profiles = [
            ProfileSummary(id: main, type: .full, hasPin: false),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        let step = ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: ownPinIDs(profiles, records: [main: bypass]))
        #expect(step == .chooseType(approval: .notNeeded))
    }

    /// No household on this device: approvers are exactly the Full profiles with a PIN here, as before.
    @Test
    func `without a household the approvers are the Full profiles with a PIN on this device`() {
        let withPin = [
            ProfileSummary(id: "parent", type: .full, hasPin: true),
            ProfileSummary(id: "other", type: .full, hasPin: false),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]
        let noPin = [
            ProfileSummary(id: "parent", type: .full, hasPin: false),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        let withPinIDs = ownPinIDs(withPin, records: [:], localPins: ["parent"])
        #expect(ProfileTypeRules.newProfileStep(for: "new", in: withPin, ownPinIDs: withPinIDs)
            == .chooseType(approval: .pin(approverIDs: ["parent"])))
        #expect(ProfileTypeRules.newProfileStep(for: "new", in: noPin, ownPinIDs: ownPinIDs(noPin, records: [:]))
            == .chooseType(approval: .notNeeded))
    }

    /// An administrator is never a household main: only its PIN on this device counts.
    @Test
    func `an administrator approves only with a PIN on this device`() throws {
        let profiles = [
            ProfileSummary(id: main, type: .full, isAdministrator: true, hasPin: false),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]

        let step = try ProfileTypeRules.newProfileStep(
            for: "new",
            in: profiles,
            ownPinIDs: ownPinIDs(profiles, records: [main: household()])
        )
        #expect(step == .chooseType(approval: .notNeeded))
    }

    /// The first profile on a device is Full with no approval. A household main signing in first is offered no
    /// PIN by its PIN on the server: its step reads only the PIN on this device, as before.
    @Test
    func `the first profile is Full with no approval, even a household main`() throws {
        let profiles = [ProfileSummary(id: main, type: nil, hasPin: false, isNew: true)]

        let step = try ProfileTypeRules.newProfileStep(
            for: main,
            in: profiles,
            ownPinIDs: ownPinIDs(profiles, records: [main: household()])
        )
        #expect(step == .firstProfile(hasPin: false))
    }

    /// A Restricted household main, or one still choosing, never approves.
    @Test
    func `only a Full household main that has chosen approves`() throws {
        let restricted = [
            ProfileSummary(id: main, type: .restricted),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]
        let pending = [
            ProfileSummary(id: main, type: nil, isNew: true),
            ProfileSummary(id: "other", type: .restricted),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]
        let records = try [main: household()]

        #expect(ProfileTypeRules.newProfileStep(for: "new", in: restricted, ownPinIDs: ownPinIDs(restricted, records: records))
            == .chooseType(approval: .notNeeded))
        #expect(ProfileTypeRules.newProfileStep(for: "new", in: pending, ownPinIDs: ownPinIDs(pending, records: records))
            == .chooseType(approval: .notNeeded))
    }

    /// An ordinary Full profile with a PIN here and the household main both approve, so "Approve as…" shows.
    @Test
    func `a household main joins the Full profiles with a PIN on this device`() throws {
        let profiles = [
            ProfileSummary(id: "parent", type: .full, hasPin: true),
            ProfileSummary(id: main, type: .full, hasPin: false),
            ProfileSummary(id: "new", type: nil, isNew: true),
        ]
        let ownPins = try ownPinIDs(profiles, records: [main: household()], localPins: ["parent"])

        let step = ProfileTypeRules.newProfileStep(for: "new", in: profiles, ownPinIDs: ownPins)
        #expect(step == .chooseType(approval: .pin(approverIDs: ["parent", main])))
    }

    // MARK: - Last Full profile

    @Test
    func `the only Full profile is the last one`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full),
            ProfileSummary(id: "kid", type: .restricted),
        ]

        #expect(ProfileTypeRules.isLastFullProfile("parent", in: profiles))
        #expect(!ProfileTypeRules.isLastFullProfile("kid", in: profiles))
    }

    @Test
    func `the last Full profile can't be made Restricted or deleted`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full),
            ProfileSummary(id: "kid", type: .restricted),
            ProfileSummary(id: "viewer", type: .full),
        ]
        let afterDemotion = [
            ProfileSummary(id: "parent", type: .full),
            ProfileSummary(id: "kid", type: .restricted),
            ProfileSummary(id: "viewer", type: .restricted),
        ]

        #expect(ProfileTypeRules.canChangeType(of: "viewer", to: .restricted, in: profiles, currentUserID: "parent"))
        #expect(ProfileTypeRules.canDelete("viewer", in: profiles, currentUserID: "parent"))
        #expect(!ProfileTypeRules.canChangeType(of: "parent", to: .restricted, in: afterDemotion, currentUserID: "viewer"))
        #expect(!ProfileTypeRules.canDelete("parent", in: afterDemotion, currentUserID: "viewer"))
    }

    @Test
    func `a Restricted profile can always be made Full or deleted`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full),
            ProfileSummary(id: "kid", type: .restricted),
        ]

        #expect(ProfileTypeRules.canChangeType(of: "kid", to: .full, in: profiles, currentUserID: "parent"))
        #expect(ProfileTypeRules.canDelete("kid", in: profiles, currentUserID: "parent"))
    }

    @Test
    func `a profile can't change its own type or delete itself`() {
        let profiles = [
            ProfileSummary(id: "parent", type: .full),
            ProfileSummary(id: "other", type: .full),
        ]

        #expect(!ProfileTypeRules.canChangeType(of: "parent", to: .restricted, in: profiles, currentUserID: "parent"))
        #expect(!ProfileTypeRules.canDelete("parent", in: profiles, currentUserID: "parent"))
    }

    // MARK: - Built-in avatars

    @Test
    func `built-in avatars have unique ids`() {
        let ids = BuiltInAvatar.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(!ids.contains(""))
        #expect(BuiltInAvatar.all.allSatisfy { !$0.title.isEmpty })
    }

    @Test
    func `an empty or unknown stored avatar means the Jellyfin picture`() {
        #expect(BuiltInAvatar.stored("") == nil)
        #expect(BuiltInAvatar.stored("removed-avatar") == nil)
        #expect(BuiltInAvatar.stored("star")?.systemImage == "star.fill")
    }
}

struct DeviceSettingsSourceTests {

    private let profiles = [
        ProfileSummary(id: "kid", type: .restricted),
        ProfileSummary(id: "parent", type: .full),
        ProfileSummary(id: "other-parent", type: .full),
    ]

    @Test
    func `the last signed-in profile's settings are kept when it's Full`() {
        #expect(ProfileTypeRules.deviceSettingsSource(lastSignedInID: "other-parent", in: profiles) == "other-parent")
    }

    @Test
    func `a Restricted last profile gives way to the first Full profile`() {
        #expect(ProfileTypeRules.deviceSettingsSource(lastSignedInID: "kid", in: profiles) == "parent")
        #expect(ProfileTypeRules.deviceSettingsSource(lastSignedInID: nil, in: profiles) == "parent")
    }

    @Test
    func `with no Full profile there's nothing to copy`() {
        let noFull = [ProfileSummary(id: "kid", type: .restricted), ProfileSummary(id: "new", type: nil, isNew: true)]

        #expect(ProfileTypeRules.deviceSettingsSource(lastSignedInID: "kid", in: noFull) == nil)
    }

    // MARK: - Approver labels

    private func approver(_ name: String, _ server: String?, _ address: String?) -> ProfileTypeRules.Approver {
        .init(username: name, serverName: server, serverAddress: address)
    }

    @Test
    func `approvers with unique usernames show just the username`() {
        let labels = ProfileTypeRules.approverLabels([approver("mum", "Attic", "attic.example"), approver("dad", "Attic", "attic.example")])
        #expect(labels == ["mum", "dad"])
    }

    @Test
    func `approvers sharing a username show their server's name`() {
        let labels = ProfileTypeRules.approverLabels([approver("mum", "Attic", "attic.example"), approver("mum", "Basement", "basement.example")])
        #expect(labels == ["mum (Attic)", "mum (Basement)"])
    }

    @Test
    func `approvers sharing a username and a server name show the server's address`() {
        let labels = ProfileTypeRules.approverLabels([
            approver("mum", "Jellyfin", "jellyfin.house.example"),
            approver("mum", "Jellyfin", "jellyfin.example.com"),
        ])
        #expect(labels == ["mum (jellyfin.house.example)", "mum (jellyfin.example.com)"])
    }

    @Test
    func `a shared username with nothing to tell them apart is numbered`() {
        let labels = ProfileTypeRules.approverLabels([approver("mum", nil, nil), approver("mum", "", "")])
        #expect(labels == ["mum 1", "mum 2"])
    }

    @Test
    func `numbering skips a label another approver already has`() {
        let labels = ProfileTypeRules.approverLabels([approver("Joe", nil, nil), approver("Joe", nil, nil), approver("Joe 1", nil, nil)])
        #expect(labels == ["Joe 2", "Joe 3", "Joe 1"])
    }

    @Test
    func `an address matching another server's name never gives two identical labels`() {
        let labels = ProfileTypeRules.approverLabels([
            approver("mum", "Attic", "a.example"),
            approver("mum", "Basement", "Attic"),
            approver("mum", "Basement", "b.example"),
        ])
        #expect(Set(labels).count == 3)
        #expect(labels == ["mum (Attic) 1", "mum (Attic) 2", "mum (b.example)"])
    }

    // MARK: - PINs (owner, 13 Nov evening)

    @Test
    func `only a Full profile sets its own PIN`() {
        #expect(ProfileTypeRules.canSetOwnPin(ProfileSummary(id: "a", type: .full)))
        #expect(!ProfileTypeRules.canSetOwnPin(ProfileSummary(id: "a", type: .restricted)))
        #expect(!ProfileTypeRules.canSetOwnPin(ProfileSummary(id: "a", type: nil)))
        #expect(!ProfileTypeRules.canSetOwnPin(ProfileSummary(id: "a", type: nil, isNew: true)))
        // A profile that's still choosing isn't Full yet, whatever is stored.
        #expect(!ProfileTypeRules.canSetOwnPin(ProfileSummary(id: "a", type: .full, isNew: true)))
        #expect(ProfileTypeRules.pinSetByFullProfileNote == "Set by a Full profile.")
    }

    @Test
    func `another profile's page sets or changes a Restricted profile's PIN, and resets any`() {
        #expect(ProfileTypeRules.managedPinActions(type: .restricted, hasPin: false) == [.set])
        #expect(ProfileTypeRules.managedPinActions(type: .restricted, hasPin: true) == [.change, .reset])
        #expect(ProfileTypeRules.managedPinActions(type: .full, hasPin: false).isEmpty)
        #expect(ProfileTypeRules.managedPinActions(type: .full, hasPin: true) == [.reset])
        #expect(ProfileTypeRules.managedPinActions(type: nil, hasPin: false).isEmpty)
        #expect(ProfileTypeRules.managedPinActions(type: nil, hasPin: true) == [.reset])
    }

    @Test
    func `resetting a PIN says who can set the next one`() {
        #expect(
            ProfileTypeRules.resetPinMessage(username: "Mia", type: .restricted)
                == "Mia will no longer need a PIN. You can set a new one here."
        )
        #expect(
            ProfileTypeRules.resetPinMessage(username: "Dad", type: .full)
                == "Dad will no longer need a PIN, and can set a new one in Settings."
        )
        #expect(
            ProfileTypeRules.resetPinMessage(username: "New", type: nil)
                == "New will no longer need a PIN."
        )
    }
}
