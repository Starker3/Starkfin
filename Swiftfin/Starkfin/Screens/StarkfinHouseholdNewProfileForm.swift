//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdProfileForm.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import StarkfinKit
import SwiftUI

// MARK: - The form

/// A new household profile on iOS, as on the Apple TV (started from its form): (spec 4a, 6). The form has:
/// - name and avatar;
/// - an optional 4-digit PIN, entered twice;
/// - the age limit and libraries;
/// - Restricted or Full (Restricted first, and the default). Full only when the main account is Full on this
///   TV (final review I2), from Settings and Who's Watching alike.
///
/// Create calls Homestead's `/create` with the main account's sign-in and PIN. The profile's type and avatar
/// are stored on this TV by its new id. From Who's Watching, the new profile then opens through `/switch`.
struct StarkfinHouseholdProfileForm: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Injected(\.userSessionManager)
    private var userSessionManager

    @Router
    private var router

    let mainID: String
    /// The main account's PIN, just entered or kept from the grace in Settings, and which (`pin` is `nil` when
    /// it has none).
    let masterPin: HouseholdMasterPin
    let opensAfterCreate: Bool

    @State
    private var name = ""
    @State
    private var avatar: BuiltInAvatar?
    @State
    private var pin: String?
    /// The main's household PIN as this TV knows it, read once (fix round 1, M7). Never shown.
    @State
    private var mainStoredPin: String?
    @State
    private var rating: Int?
    @State
    private var mainLimit: Int?
    @State
    private var libraries: LibraryChoice = .all
    @State
    private var type: ProfileType = .default
    /// Restricted only until the main account is known to be Full here (final review I2).
    @State
    private var typeOptions: [ProfileType] = [.restricted]
    @State
    private var ratingOptions: [RatingOption] = []
    @State
    private var libraryList: [HomesteadLibrary] = []
    @State
    private var isLoaded = false
    @State
    private var isCreating = false
    @State
    private var error: Error?
    /// Set once `/create` has returned: this form never creates a second profile (a failed open then closes it).
    @State
    private var createdID: String?
    @State
    private var closesAfterError = false
    /// The app was left while a Create was under way: if no profile comes of it, the form closes (NER-1008).
    @State
    private var leftDuringCreate = false

    private var mainName: String {
        StarkfinProfileStore.users.first { HouseholdRules.sameID($0.id, mainID) }?.username ?? ""
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)

                // BuiltInAvatar isn't Hashable: tagged by id.
                Picker("Avatar", selection: Binding(
                    get: { avatar?.id ?? "" },
                    set: { avatar = BuiltInAvatar.stored($0) }
                )) {
                    Text("Letter")
                        .tag("")

                    ForEach(BuiltInAvatar.all) { option in
                        StarkfinBuiltInAvatarLabel(avatar: option)
                            .tag(option.id)
                    }
                }
            } header: {
                Text("Profile")
            }

            Section {
                // Straight to the prompt: no length choice (owner, 15 Nov).
                Button(pin == nil ? "Set PIN" : "Change PIN") {
                    setPin()
                }

                if pin != nil {
                    Button("Remove PIN", role: .destructive) {
                        pin = nil
                    }
                }
            } header: {
                Text("PIN")
            } footer: {
                // It opens this profile only. It may be the household PIN; when this TV knows that's so, it says
                // so once, without fetching anything (owner, 15 Nov).
                Text(HouseholdCopy.profilePinFooter(sharesHouseholdPin: HouseholdPinRules.sharesHouseholdPin(
                    profilePin: pin,
                    householdPin: masterPin.pin ?? mainStoredPin
                )))
            }

            StarkfinHouseholdAgeLimitSection(rating: $rating, options: ratingOptions, mainName: mainName, isEnabled: isLoaded)

            StarkfinHouseholdLibrariesSection(
                libraries: $libraries,
                libraryList: libraryList,
                mainName: mainName,
                isEnabled: isLoaded
            )

            Section {
                Picker("Profile type", selection: $type) {
                    ForEach(typeOptions) { option in
                        Text(option.title)
                            .tag(option)
                    }
                }
            } header: {
                Text("Profile type")
            } footer: {
                if typeOptions.contains(.full) {
                    Text(type.summary)
                } else {
                    Text("\(type.summary) \(HouseholdCopy.onlyFullMakesFull)")
                }
            }

            Section {
                Button("Create") {
                    create()
                }
                .disabled(!isLoaded || isCreating || createdID != nil || HouseholdFormRules.trimmedName(name) == nil)
            }
        }
        .navigationTitle(HouseholdCopy.newProfileFor(main: mainName))
        .toolbarTitleDisplayMode(.inline)
        .onAppear {
            mainStoredPin = StarkfinProfileStore.users
                .first { HouseholdRules.sameID($0.id, mainID) }
                .flatMap { StarkfinHouseholdMainPin.storedPin(of: $0) }
        }
        .task {
            await load()
        }
        .errorMessage($error)
        .onChange(of: error != nil) { _, hasError in
            // After a failed open the profile exists: leave once the message is dismissed.
            if !hasError, closesAfterError {
                router.dismiss()
            }
        }
        .onSceneDidEnterBackground {
            // As on the Apple TV: the main account's PIN approves this form only while someone is at it, so
            // leaving the app closes it, and the PIN with it (NER-1008). Not on resigning active, which Control
            // Centre, a banner or the app switcher also cause, and not while a Create the PIN already approved is
            // under way: that closes the form itself, also when it fails before a profile exists.
            guard !isCreating else {
                leftDuringCreate = true
                return
            }
            guard createdID == nil else { return }

            router.dismiss()
        }
    }

    /// The server's ratings (never above the main account's own limit) and the main account's libraries.
    private func load() async {
        do {
            let household = try StarkfinHouseholdManager.household(mainID: mainID)
            // The main account's PIN approves a Full profile only when it's Full itself (spec 4a, final review I2).
            typeOptions = HouseholdFormRules.typeOptions(main: household.main.starkfinProfileSummary)
            type = HouseholdFormRules.allowedType(type, options: typeOptions)
            let ratings = try await household.client.ratings()
            let fetchedLibraries = try await household.client.libraries()

            let limit = household.main.data.policy?.maxParentalRating
            mainLimit = limit
            ratingOptions = HouseholdFormRules.ratingOptions(ratings.ratings, mainLimit: limit, current: nil)
            rating = HouseholdFormRules.defaultRating(ratingOptions)
            libraryList = fetchedLibraries
            isLoaded = true
        } catch {
            guard !starkfinIsCancellation(error) else { return }

            self.error = StarkfinHouseholdManager.error(error, mainName: mainName)
        }
    }

    private func setPin() {
        Task { @MainActor in
            do {
                pin = try await StarkfinHouseholdPin.ask(
                    profileName: HouseholdFormRules.trimmedName(name) ?? "this profile",
                    authenticationAction: authenticationAction
                )
            } catch {
                guard !starkfinIsCancellation(error) else { return }

                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    private func create() {
        guard createdID == nil, !isCreating else { return }
        guard let profileName = HouseholdFormRules.trimmedName(name) else {
            error = ErrorMessage(HouseholdCopy.enterName)
            return
        }

        isCreating = true

        Task { @MainActor in
            defer { isCreating = false }

            do {
                let household = try StarkfinHouseholdManager.household(mainID: mainID)
                // A household PIN kept from the grace in Settings that Homestead refuses is asked for again
                // (owner, 16 Nov).
                var answer: HomesteadCreateResult?
                try await StarkfinHouseholdManager.retryingKeptPin(
                    masterPin,
                    of: household.main,
                    reason: HouseholdCopy.mainPinToAdd(main: household.main.username),
                    authenticationAction: authenticationAction
                ) { masterPin in
                    answer = try await household.client.create(HouseholdFormRules.createFields(
                        name: profileName,
                        avatarColor: HouseholdFormRules.avatarColor(avatar),
                        rating: rating,
                        mainLimit: mainLimit,
                        libraries: libraries,
                        libraryList: libraryList,
                        pin: pin,
                        masterPin: masterPin,
                        // A built-in avatar becomes the new profile's picture in Homestead too (NER-1080).
                        profileImage: StarkfinServerAvatar.newHouseholdPicture(for: avatar)
                    ))
                }
                guard let created = answer else { throw ErrorMessage(L10n.unknownError) }

                // Never an account already here that isn't a household profile: its type could be made Full below
                // (NER-1015).
                guard HouseholdRules.acceptsCreatedProfileID(
                    created.profileUserId,
                    stored: StarkfinHouseholdStore.storedProfiles(StarkfinProfileStore.users)
                ) else {
                    throw ErrorMessage(HouseholdCopy.createdIDInUse)
                }

                createdID = created.profileUserId

                if let avatar {
                    await StarkfinServerAvatar.recordHouseholdCopy(
                        of: avatar,
                        profileID: created.profileUserId,
                        client: household.client,
                        serverURL: household.server.effectiveServerURL
                    )
                }

                // Its type and avatar are stored on this TV (spec 5, plan D11), under the id as Homestead wrote
                // it and under the normalised id the profile is saved with once opened (P20).
                for key in Set([created.profileUserId, HouseholdRules.normalizedID(created.profileUserId)]) {
                    StoredValues[.User.starkfinProfileType(id: key)] = HouseholdFormRules.allowedType(type, options: typeOptions).rawValue
                    StoredValues[.User.starkfinAvatar(id: key)] = avatar?.id ?? ""
                }

                await StarkfinHouseholdStore.refresh(accountID: mainID)

                // "Make this a household" (plan Task 17): the main account's PIN here becomes the household's
                // parent PIN on Homestead. If that fails, the message shows and the form closes, as after a
                // failed open: the profile exists.
                try await StarkfinHouseholdPinSync.profileCreated(for: household.main)

                UIDevice.feedback(.success)

                guard opensAfterCreate else {
                    router.dismiss()
                    return
                }

                // Spec 4a: it opens like any household profile, with the PIN just set.
                let tile = HouseholdTile(
                    profileID: created.profileUserId,
                    mainID: mainID,
                    name: created.profileName ?? profileName,
                    needsPin: pin != nil,
                    isAvailable: true
                )
                try await StarkfinHouseholdOpener.open(
                    tile,
                    server: household.server,
                    authenticationAction: authenticationAction,
                    userSessionManager: userSessionManager,
                    pin: pin
                )
                router.dismiss()
            } catch {
                // The app was left while this Create ran and no profile came of it: the form closes, as leaving it
                // does (NER-1008).
                if createdID == nil, leftDuringCreate {
                    router.dismiss()
                    return
                }
                // Created already: the profile is listed, so the form closes (silently when cancelled).
                if createdID != nil {
                    guard !starkfinIsCancellation(error) else {
                        router.dismiss()
                        return
                    }

                    closesAfterError = true
                }
                guard !starkfinIsCancellation(error) else { return }

                UIDevice.feedback(.error)
                self.error = StarkfinHouseholdManager.error(error, mainName: mainName)
            }
        }
    }
}
