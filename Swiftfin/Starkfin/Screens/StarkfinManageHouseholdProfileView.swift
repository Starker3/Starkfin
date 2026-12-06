//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Household/StarkfinManageHouseholdProfileView.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import Logging
import StarkfinKit
import SwiftUI

/// A household profile's page on iOS, as on the Apple TV (started from its view of the same name), from its main account's Settings >
/// Profiles > Household profiles (spec 6):
/// - name, avatar, age limit and libraries;
/// - Set, Change or Remove PIN;
/// - Full or Restricted, and PIN to leave (as on other profiles' pages), which stay on this TV;
/// - Delete profile, which deletes it on the server.
///
/// Every server change is an `/update` or `/delete` with the main account's PIN, asked for once per visit.
/// Each update sends the current name, colour, age limit and libraries, so nothing resets (plan D3). Without
/// the profile's current age limit nothing is sent: the page says so and offers only Delete and the choices
/// stored on this TV.
///
/// iOS only (the Apple TV's page is unchanged; text entry there always ends with a submit): the name, avatar, age
/// limit, libraries, profile type and PIN to leave are held until **Save changes**, which shows whenever one of them
/// differs from what's saved (owner, 26 Nov; NER-1010: a name was saved only on Return, so typing one and tapping
/// Back lost it). The PIN buttons and Delete still act at once, and a PIN change never sends unsaved fields.
struct StarkfinManageHouseholdProfileView: View {

    private static let logger = Logger.swiftfin()

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    /// Restricted profiles with PIN to leave on (NER-935).
    @Default(.starkfinPinToLeave)
    private var pinToLeave

    @Router
    private var router

    let mainID: String
    let profileID: String
    let onChange: () -> Void

    @State
    private var member: HouseholdMember?
    @State
    private var name: String
    /// The built-in avatar chosen here; stored on this TV once the server has its colour.
    @State
    private var avatarID: String
    /// The profile type stored on this device.
    @State
    private var type: ProfileType
    /// The page's choice of type, saved by Save changes (NER-1010).
    @State
    private var draftType: ProfileType
    /// The page's choice of PIN to leave, saved by Save changes (NER-1010).
    @State
    private var draftPinToLeave: Bool
    /// Save changes is working through its steps.
    @State
    private var isSavingChanges = false
    @State
    private var libraries: LibraryChoice
    @State
    private var rating: Int?
    @State
    private var mainLimit: Int?
    @State
    private var ratingOptions: [RatingOption] = []
    @State
    private var libraryList: [HomesteadLibrary] = []
    /// What the server last accepted.
    @State
    private var saved: HouseholdProfileFieldValues?
    /// The age limit is known, so updates can be sent (plan D3).
    @State
    private var canUpdate = false
    @State
    private var hasLoaded = false
    /// The last change queued: each one waits for the one before (with its refresh), so changes reach the
    /// server in order and none is dropped.
    @State
    private var saveChain: Task<Void, Never>?
    /// Changes queued or being sent.
    @State
    private var pendingSaves = 0
    /// A field change is queued and not yet sent. It sends the state as it is when its turn comes, so later
    /// field changes join it.
    @State
    private var hasQueuedFieldSave = false
    /// Bumped by a failed change: changes queued before it are dropped unsent, so no main-PIN prompt opens
    /// over its message. Changes made after it queue as usual.
    @State
    private var saveGeneration = 0
    /// PIN changes queued or being sent, so a second identical one (two Remove PIN presses) isn't queued.
    @State
    private var queuedPinChanges: [PinChange] = []
    @State
    private var isDeleting = false
    /// The PIN set for this profile on this visit is also the household PIN, worked out when it was sent. The
    /// page keeps no PIN: the household PIN for each change comes from the grace in Settings, which holds it
    /// for a minute at most (owner, 16 Nov; fix round 1, I1).
    @State
    private var pinSharesHouseholdPin = false
    /// The main's household PIN as this TV knows it, read once (fix round 1, M7). Never shown.
    @State
    private var mainStoredPin: String?
    @State
    private var isConfirmingDelete = false
    /// Back with unsaved changes asks first (owner, 26 Nov; NER-1010).
    @State
    private var isConfirmingDiscard = false
    /// PIN to leave waiting for a Lock PIN to be set first (NER-935).
    @State
    private var lockPinFirst: StarkfinLockTurnOnRequest?
    @State
    private var error: Error?

    init(mainID: String, profileID: String, onChange: @escaping () -> Void) {
        self.mainID = mainID
        self.profileID = profileID
        self.onChange = onChange

        let record = StarkfinHouseholdStore.record(for: mainID)
        let member = record?.profiles.first { HouseholdRules.sameID($0.id, profileID) }
        let storageIDs = Self.storageIDs(of: profileID)

        _member = State(initialValue: member)
        _name = State(initialValue: member?.name ?? "")
        _avatarID = State(initialValue: storageIDs.lazy
            .map { StoredValues[.User.starkfinAvatar(id: $0)] }
            .first { !$0.isEmpty } ?? "")
        _libraries = State(initialValue: member.map(HouseholdFormRules.libraryChoice(for:)) ?? .all)
        let storedType = record
            .flatMap { StarkfinHouseholdLock.types([mainID: $0])[HouseholdRules.normalizedID(profileID)] } ?? .restricted
        _type = State(initialValue: storedType)
        _draftType = State(initialValue: storedType)
        _draftPinToLeave = State(initialValue: storageIDs.contains { Defaults[.starkfinPinToLeave].contains($0) })
    }

    // MARK: - Derived

    private var mainName: String {
        StarkfinProfileStore.users.first { HouseholdRules.sameID($0.id, mainID) }?.username ?? ""
    }

    private var displayName: String {
        saved?.name ?? member?.name ?? name
    }

    /// Homestead's record says it has a PIN. The local `starkfinHasPin` is always false for a household profile.
    private var hasPin: Bool {
        member?.hasPin ?? false
    }

    private var loadFailed: Bool {
        hasLoaded && !canUpdate
    }

    /// PIN to leave as stored on this device.
    private var isPinToLeaveOn: Bool {
        Self.storageIDs(of: profileID).contains { pinToLeave.contains($0) }
    }

    /// The fields as the page shows them.
    private var fields: HouseholdProfileFieldValues {
        HouseholdProfileFieldValues(name: name, avatarID: avatarID, rating: rating, libraries: libraries)
    }

    /// What Save changes would save; it shows while there's anything (NER-1010).
    private var edits: HouseholdProfileEdits {
        HouseholdProfileEditRules.edits(
            savedFields: canUpdate ? saved : nil,
            fields: fields,
            savedType: type,
            type: draftType,
            savedPinToLeave: isPinToLeaveOn,
            pinToLeave: draftPinToLeave
        )
    }

    /// The ids this profile's choices on this TV are stored under: Homestead's, its normalised form and the id
    /// it's stored with once opened here, which may be written differently (P20).
    private static func storageIDs(of profileID: String) -> [String] {
        var ids = [profileID, HouseholdRules.normalizedID(profileID)]
        ids += StarkfinProfileStore.users.filter { HouseholdRules.sameID($0.id, profileID) }.map(\.id)

        var seen: Set<String> = []
        return ids.filter { seen.insert($0).inserted }
    }

    /// Whether this profile's server PIN is a way out of the profile lock now (spec 5): Full, a PIN on
    /// Homestead's record, not skipped on the local network, and its main account's sign-in usable (P3).
    private var isServerPinWayOut: Bool {
        StarkfinHouseholdLock.serverPinWayOuts().contains { HouseholdRules.sameID($0.profileID, profileID) }
    }

    /// The profile as the lock rules see a way out going: Full with a PIN.
    private var wayOutSummary: ProfileSummary {
        ProfileSummary(id: Self.storageIDs(of: profileID).last ?? profileID, type: .full, hasPin: true)
    }

    // MARK: - Body

    var body: some View {
        Form {
            // The avatar and name, as the Apple TV's side image (PlatformForm doesn't show `image:` on iOS).
            Section {
                VStack(spacing: 12) {
                    StarkfinHouseholdAvatar(
                        tile: HouseholdTile(
                            profileID: profileID,
                            mainID: mainID,
                            name: displayName,
                            needsPin: hasPin,
                            isAvailable: true,
                            profileImage: member?.profileImage,
                            pictureBackground: member?.pictureBackground
                        ),
                        size: 120
                    )

                    Text(displayName)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundStyle(StarkfinTheme.text)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            if loadFailed {
                Section {} footer: {
                    Text(HouseholdCopy.loadFailed)
                }
            } else {
                profileSection

                StarkfinHouseholdAgeLimitSection(
                    rating: $rating,
                    options: ratingOptions,
                    mainName: mainName,
                    isEnabled: canUpdate
                )

                StarkfinHouseholdLibrariesSection(
                    libraries: $libraries,
                    libraryList: libraryList,
                    mainName: mainName,
                    isEnabled: canUpdate
                )

                pinSection
            }

            typeSection

            if draftType == .restricted {
                pinToLeaveSection
            }

            Section {
                Button(HouseholdCopy.deleteProfile, role: .destructive) {
                    isConfirmingDelete = true
                }
                .disabled(isDeleting)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if edits.hasChanges {
                saveChangesButton
            }
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationTitle(displayName)
        // With unsaved changes, Back asks first: the system Back button (and its swipe) is swapped for one that
        // does (owner, 26 Nov; NER-1010).
        .navigationBarBackButtonHidden(HouseholdProfileEditRules.asksBeforeLeaving(edits))
        .toolbar {
            if HouseholdProfileEditRules.asksBeforeLeaving(edits) {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isConfirmingDiscard = true
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                }
            }
        }
        .confirmationDialog(HouseholdProfileEditRules.discardTitle, isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button(HouseholdProfileEditRules.discardButton, role: .destructive) {
                router.dismiss()
            }
            Button(HouseholdProfileEditRules.keepEditingButton, role: .cancel) {}
        }
        // PIN to leave turned on or off elsewhere (a PIN removal ends it): the page's choice follows, unless it
        // was already changed here.
        .onChange(of: isPinToLeaveOn) { oldValue, newValue in
            if draftPinToLeave == oldValue {
                draftPinToLeave = newValue
            }
        }
        .onAppear {
            mainStoredPin = StarkfinProfileStore.users
                .first { HouseholdRules.sameID($0.id, mainID) }
                .flatMap { StarkfinHouseholdMainPin.storedPin(of: $0) }
        }
        .task {
            await load()
        }
        .alert(HouseholdCopy.deleteTitle(name: displayName), isPresented: $isConfirmingDelete) {
            Button(L10n.delete, role: .destructive) {
                delete()
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(HouseholdCopy.deleteMessage(name: displayName))
        }
        .starkfinSetLockPinFirst($lockPinFirst, error: $error, onLockPinSet: onChange)
        .errorMessage($error)
    }

    // MARK: - Sections

    /// At the foot of the page while anything differs from what's saved (NER-1010).
    private var saveChangesButton: some View {
        Button {
            saveChanges()
        } label: {
            Text("Save changes")
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isSavingChanges || isDeleting)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private var profileSection: some View {
        Section {
            TextField("Name", text: $name)

            Picker("Avatar", selection: $avatarID) {
                Text("Letter")
                    .tag("")

                ForEach(BuiltInAvatar.all) { avatar in
                    StarkfinBuiltInAvatarLabel(avatar: avatar)
                        .tag(avatar.id)
                }
            }
        } header: {
            Text("Profile")
        }
        .disabled(!canUpdate)
    }

    /// A 4-digit PIN, entered twice (owner, 15 Nov): straight to the prompt, no length choice. Homestead keeps
    /// it, never this TV.
    private var pinSection: some View {
        Section {
            Button(hasPin ? "Change PIN" : "Set PIN") {
                setPin()
            }

            if hasPin {
                Button("Remove PIN", role: .destructive) {
                    removePin()
                }
            }
        } header: {
            Text("PIN")
        } footer: {
            // It opens this profile only. It may be the household PIN; when this TV knows that's so, it says so
            // once, without fetching anything (owner, 15 Nov).
            Text(HouseholdCopy.profilePinFooter(sharesHouseholdPin: hasPin && pinSharesHouseholdPin))
        }
        .disabled(!canUpdate)
    }

    private var typeSection: some View {
        Section {
            Picker("Profile type", selection: $draftType) {
                ForEach([ProfileType.restricted, .full]) { option in
                    Text(option.title)
                        .tag(option)
                }
            }
        } header: {
            Text("Profile type")
        } footer: {
            Text(draftType.summary)
        }
    }

    /// Saved with Save changes, as on other profiles' pages (NER-935): turning it on runs the turn-on check.
    private var pinToLeaveSection: some View {
        Section {
            Toggle("PIN to leave", isOn: $draftPinToLeave)
        }
    }

    // MARK: - Loading

    /// The profile as Homestead lists it, the server's ratings and libraries, and its age limit from Jellyfin
    /// (plan D3). Without any of them, nothing is sent.
    private func load() async {
        // Once the profile has loaded, the page keeps its own fields: running again when the page reappears would
        // replace changes not saved yet (NER-1010).
        guard !canUpdate else { return }

        do {
            let household = try StarkfinHouseholdManager.household(mainID: mainID)
            guard let found = household.record.profiles.first(where: { HouseholdRules.sameID($0.id, profileID) }) else {
                throw ErrorMessage(HouseholdCopy.profileGone)
            }

            member = found
            name = found.name
            libraries = HouseholdFormRules.libraryChoice(for: found)

            let limit = household.main.data.policy?.maxParentalRating
            let ratings = try await household.client.ratings()
            let fetchedLibraries = try await household.client.libraries()

            // Its current limit: without it, an update would reset it (plan D3).
            let current: Int?
            do {
                current = try await household.client.user(id: found.id).policy?.maxParentalRating
            } catch {
                guard !starkfinIsCancellation(error) else { return }

                canUpdate = false
                hasLoaded = true
                return
            }

            mainLimit = limit
            libraryList = fetchedLibraries
            rating = current
            ratingOptions = HouseholdFormRules.ratingOptions(ratings.ratings, mainLimit: limit, current: current)
            saved = HouseholdProfileFieldValues(name: found.name, avatarID: avatarID, rating: current, libraries: libraries)
            canUpdate = true
            hasLoaded = true
        } catch {
            guard !starkfinIsCancellation(error) else { return }

            canUpdate = false
            hasLoaded = true
            self.error = StarkfinHouseholdManager.error(error, mainName: mainName)
        }
    }

    // MARK: - Changes

    /// `call` with the main's PIN, asked for at each change unless the grace in Settings skips the prompt: the
    /// minute applies here as everywhere, and nothing outlives it (owner, 16 Nov; fix round 1, I1). A kept PIN
    /// that Homestead refuses is asked for again, once. Returns the PIN that worked.
    @discardableResult
    private func withMasterPin(of main: UserState, _ call: (String?) async throws -> Void) async throws -> String? {
        let reason = HouseholdCopy.mainPinToChange(main: main.username)
        let kept = try await StarkfinHouseholdManager.masterPin(of: main, reason: reason, authenticationAction: authenticationAction)
        return try await StarkfinHouseholdManager.retryingKeptPin(
            kept,
            of: main,
            reason: reason,
            authenticationAction: authenticationAction,
            call
        )
        .pin
    }

    /// Saves what the page holds, in turn: the fields to Homestead (the main account's PIN), then the profile type
    /// (the one gate), then PIN to leave (its turn-on check, or the gate to turn it off). A step that's refused or
    /// cancelled stops there and keeps the page's changes, so Save changes stays (NER-1010).
    private func saveChanges() {
        let edits = self.edits
        guard edits.hasChanges, !isSavingChanges, !isDeleting else { return }

        isSavingChanges = true

        Task { @MainActor in
            defer { isSavingChanges = false }

            if edits.sendsFields {
                let generation = saveGeneration
                save()
                await waitForSaves()

                guard generation == saveGeneration else { return }
            }

            if let newType = edits.newType {
                let reason = newType == .full
                    ? "Enter your PIN to make \(displayName) a Full profile"
                    : "Enter your PIN to make \(displayName) a Restricted profile"

                // Starkfin household profiles: through the one gate, so the main gives its household PIN either way
                // (fix round 1, C1).
                guard await passesGate(newType == .full ? .makeFull : .makeRestricted, reason: reason) else { return }

                store(newType)
            }

            if let turnOn = edits.newPinToLeave {
                await savePinToLeave(turnOn)
            }
        }
    }

    /// As on other profiles' pages (NER-935): turning it on runs the turn-on check; turning it off asks for the
    /// main's household PIN (fix round 1, C1).
    private func savePinToLeave(_ turnOn: Bool) async {
        let ids = Self.storageIDs(of: profileID)

        if turnOn {
            StarkfinProfileLockPrompt.turnOn(
                StarkfinLockTurnOnRequest(target: .pinToLeave(username: displayName)) {
                    // Under every id it may be stored with once opened here (P20).
                    pinToLeave.formUnion(Self.storageIDs(of: profileID))
                },
                authenticationAction: authenticationAction,
                needsLockPin: { lockPinFirst = $0 },
                failed: { error = $0 }
            )
        } else if await passesGate(.pinToLeaveOff, reason: "Enter your PIN to turn off PIN to leave for \(displayName)") {
            pinToLeave.subtract(ids)
        }
    }

    /// Queues a change to the server. It's sent once every earlier change is done (owner's review: a PIN
    /// change or Delete made while a change is being sent waits, it's never dropped). A field change already
    /// waiting takes in later field changes, since it sends the state as it is when its turn comes.
    /// `removesWayOut` gives the lock removal when the profile's server PIN is a way out at sending time.
    private func save(pin pinChange: PinChange = .keep, removesWayOut: ((ProfileSummary) -> PinRemoval)? = nil) {
        guard canUpdate, !isDeleting else { return }

        let isFieldChange = pinChange == .keep && removesWayOut == nil
        if isFieldChange {
            guard !hasQueuedFieldSave else { return }

            hasQueuedFieldSave = pendingSaves > 0
        } else {
            guard !queuedPinChanges.contains(pinChange) else { return }

            queuedPinChanges.append(pinChange)
        }

        let previous = saveChain
        let waits = previous != nil && pendingSaves > 0
        let generation = saveGeneration
        pendingSaves += 1

        saveChain = Task { @MainActor in
            await previous?.value
            if isFieldChange, waits {
                hasQueuedFieldSave = false
            }

            // An earlier change failed after this one was queued: it's dropped unsent.
            if generation == saveGeneration {
                await send(pin: pinChange, removesWayOut: removesWayOut)
            }

            if !isFieldChange, let index = queuedPinChanges.firstIndex(of: pinChange) {
                queuedPinChanges.remove(at: index)
            }
            pendingSaves -= 1
        }
    }

    /// Waits for every queued change, with its refresh, to finish.
    private func waitForSaves() async {
        while pendingSaves > 0, let chain = saveChain {
            await chain.value
        }
    }

    /// Sends the profile (plan D3: name, colour, age limit clamped to the main account's, and libraries, every
    /// time): Save changes sends the page's fields, a PIN change what the server last accepted. A refused or
    /// cancelled change leaves the page's fields as they are, so Save changes stays (NER-1010).
    private func send(pin pinChange: PinChange, removesWayOut: ((ProfileSummary) -> PinRemoval)?) async {
        // A PIN change sends what the server last accepted, never the page's unsaved changes (NER-1010).
        let isFieldChange = pinChange == .keep && removesWayOut == nil
        let source = isFieldChange ? fields : (saved ?? fields)

        do {
            let household = try StarkfinHouseholdManager.household(mainID: mainID)
            let profileName = HouseholdFormRules.trimmedName(source.name) ?? saved?.name ?? displayName
            let sentAvatarID = source.avatarID
            // A newly chosen built-in avatar becomes the profile's picture in Homestead, unless someone else set that
            // picture (NER-1080).
            let sentAvatar = HouseholdFormRules.avatarToSend(avatarID: sentAvatarID, savedAvatarID: saved?.avatarID)
            let sentPicture = await StarkfinServerAvatar.householdPicture(
                for: sentAvatar,
                profileID: member?.id ?? profileID,
                client: household.client,
                serverURL: household.server.effectiveServerURL
            )
            let sentRating = HouseholdFormRules.clampedRating(source.rating, mainLimit: mainLimit)
            let sentLibraries = source.libraries
            // Decided just before sending, from Homestead's record: the local `starkfinHasPin` is always false.
            let removal = isServerPinWayOut ? removesWayOut?(wayOutSummary) : nil

            let usedMasterPin = try await withMasterPin(of: household.main) { masterPin in
                try await household.client.update(HouseholdFormRules.updateFields(
                    profileID: member?.id ?? profileID,
                    name: profileName,
                    avatarColor: HouseholdFormRules.avatarColor(BuiltInAvatar.stored(sentAvatarID)) ?? member?.avatarColor,
                    rating: sentRating,
                    mainLimit: mainLimit,
                    libraries: sentLibraries,
                    libraryList: libraryList,
                    pin: pinChange,
                    masterPin: masterPin,
                    profileImage: sentPicture
                ))
            }

            if let sentAvatar, sentPicture != nil {
                await StarkfinServerAvatar.recordHouseholdCopy(
                    of: sentAvatar,
                    profileID: member?.id ?? profileID,
                    client: household.client,
                    serverURL: household.server.effectiveServerURL
                )
            }

            // The avatar is stored on this TV under every id the profile may be stored with (plan D11, P20).
            for id in Self.storageIDs(of: profileID) {
                StoredValues[.User.starkfinAvatar(id: id)] = sentAvatarID
            }
            saved = HouseholdProfileFieldValues(
                name: profileName,
                avatarID: sentAvatarID,
                rating: sentRating,
                libraries: sentLibraries
            )
            if case let .set(newPin) = pinChange {
                pinSharesHouseholdPin = HouseholdPinRules.sharesHouseholdPin(
                    profilePin: newPin,
                    householdPin: usedMasterPin ?? mainStoredPin
                )
            }
            if isFieldChange, !hasQueuedFieldSave {
                name = profileName
                rating = sentRating
            }

            // A Full profile's server PIN going turns PIN to leave off, with the notice (spec 5).
            if let removal {
                StarkfinHouseholdLock.apply([removal])
            }

            await StarkfinHouseholdStore.refresh(accountID: mainID)
            if let refreshed = StarkfinHouseholdStore.record(for: mainID)?
                .profiles
                .first(where: { HouseholdRules.sameID($0.id, profileID) })
            {
                member = refreshed
            }
            UIDevice.feedback(.success)
            onChange()
        } catch {
            // Every change queued behind this one, a queued Delete included, is dropped unsent (this one is
            // still counted in `pendingSaves`).
            let droppedOthers = pendingSaves > 1 || isDeleting
            saveGeneration += 1
            hasQueuedFieldSave = false
            // The page keeps its changes, so Save changes stays to try again (NER-1010).

            if starkfinIsCancellation(error) {
                if droppedOthers {
                    self.error = ErrorMessage(Self.otherChangesNotSaved)
                }
                return
            }

            UIDevice.feedback(.error)

            let message = StarkfinHouseholdManager.error(error, mainName: mainName).localizedDescription
            self.error = ErrorMessage(droppedOthers ? "\(message) \(Self.otherChangesNotSaved)" : message)
        }
    }

    private static let otherChangesNotSaved = "Your other changes weren't saved."

    private func setPin() {
        Task { @MainActor in
            do {
                let pin = try await StarkfinHouseholdPin.ask(
                    profileName: displayName,
                    authenticationAction: authenticationAction
                )
                save(pin: .set(pin))
            } catch {
                guard !starkfinIsCancellation(error) else { return }

                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    /// A Full profile's server PIN going removes a way out of the lock: PIN to leave turns off, with the notice
    /// (spec 5).
    private func removePin() {
        pinSharesHouseholdPin = false
        save(pin: .remove, removesWayOut: PinRemoval.profilePin)
    }

    /// The one gate (`StarkfinHouseholdGate`) has passed. Cancel is `false` with no message.
    private func passesGate(_ change: ProfileChange, reason: String) async -> Bool {
        do {
            try await StarkfinHouseholdGate.confirm(change, reason: reason, authenticationAction: authenticationAction)
            return true
        } catch {
            if !starkfinIsCancellation(error) {
                UIDevice.feedback(.error)
                self.error = error
            }
            return false
        }
    }

    private func store(_ newValue: ProfileType) {
        let removal: PinRemoval? = newValue == .restricted && isServerPinWayOut ? .madeRestricted(wayOutSummary) : nil

        type = newValue
        draftType = newValue
        for id in Self.storageIDs(of: profileID) {
            StoredValues[.User.starkfinProfileType(id: id)] = newValue.rawValue
        }

        if let removal {
            StarkfinHouseholdLock.apply([removal])
        }

        // A change of type turns Open straight into off (NER-956).
        StarkfinOpenStraightInto.revalidate()
        onChange()
    }

    /// Deletes it on the server with its watch history (spec 6), then from this TV through the usual removal:
    /// its sign-in is ended if it was opened here, and what's stored for it goes.
    private func delete() {
        guard !isDeleting else { return }

        // Never the signed-in profile: this page is only reached while signed in as its main account.
        if let current = Container.shared.currentUserSession()?.user, HouseholdRules.sameID(current.id, profileID) {
            error = ErrorMessage(L10n.unknownError)
            return
        }

        // No new change is queued from here; the ones already queued finish first.
        isDeleting = true
        let generation = saveGeneration

        Task { @MainActor in
            defer { isDeleting = false }

            await waitForSaves()
            // A queued change failed: Delete is dropped with the others, and its row works again.
            guard generation == saveGeneration else { return }

            // Decided once the earlier changes are done, from Homestead's record.
            let removal: PinRemoval? = isServerPinWayOut ? .profileDeleted(wayOutSummary) : nil

            do {
                let household = try StarkfinHouseholdManager.household(mainID: mainID)
                try await withMasterPin(of: household.main) { masterPin in
                    try await household.client.delete(profileID: member?.id ?? profileID, masterPin: masterPin)
                }

                removeFromThisTV()

                // A Full profile's server PIN was a way out: PIN to leave turns off, with the notice (spec 5).
                if let removal {
                    StarkfinHouseholdLock.apply([removal])
                }

                await StarkfinHouseholdStore.refresh(accountID: mainID)
                UIDevice.feedback(.success)
                onChange()
                router.dismiss()
            } catch {
                guard !starkfinIsCancellation(error) else { return }

                UIDevice.feedback(.error)
                self.error = StarkfinHouseholdManager.error(error, mainName: mainName)
            }
        }
    }

    /// The stored profile goes through `UserState.delete` (its sign-in ended on the server, its settings and
    /// PIN to leave flag gone). Its type and avatar, stored by Homestead's id too, go as well.
    private func removeFromThisTV() {
        let ids = Self.storageIDs(of: profileID)
        let stored = StarkfinProfileStore.users.filter { HouseholdRules.sameID($0.id, profileID) }

        for user in stored {
            do {
                try user.delete()
                Notifications[.starkfinDidDeleteProfile].post(user.id)
            } catch {
                Self.logger.error(
                    "Couldn't remove a deleted household profile from this device",
                    metadata: ["error": .string(error.localizedDescription)]
                )
            }
        }

        for id in ids where !stored.contains(where: { $0.id == id }) {
            try? AnyStoredData.deleteAll(ownerID: id)
        }

        pinToLeave.subtract(ids)
    }
}
