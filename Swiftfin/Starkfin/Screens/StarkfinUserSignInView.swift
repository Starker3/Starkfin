//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Views/UserSignInView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import JellyfinAPI
import Logging
import SwiftUI

/// Password sign-in in the Starkfin look (iOS foundation spec 3, owner 17 Nov). Swiftfin's behaviour: the view
/// model of `UserSignInView`, plus what the Apple TV adds to it (that view's tvOS branch):
/// - Show password (NER-803) and plain sign-in errors (`StarkfinSignInError`, `SignInErrorMessage`);
/// - a new profile, or one signed in again that isn't Full, chooses its type once signed in;
/// - after any password sign-in, the quiet household check (household profiles spec 3);
/// - signing a household main in again replaces its stored sign-in without asking (spec 4).
///
/// There's no local PIN or Security choice here: a PIN is set once signed in (`StarkfinNewProfileView`), as on
/// the Apple TV.
struct StarkfinUserSignInView: View {

    private enum Field: Hashable {
        case username
        case password
    }

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Injected(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @FocusState
    private var focusedTextField: Field?

    @Router
    private var router

    @State
    private var existingUser: UserSignInViewModel.UserStateDataPair?
    @State
    private var password = ""
    @State
    private var username: String

    @StateObject
    private var viewModel: UserSignInViewModel

    private let replacesSignIn: Bool

    /// - Parameter username: a household main account signing in again, its username filled in.
    init(server: ServerState, username: String? = nil) {
        self._viewModel = StateObject(wrappedValue: {
            // Its `@Stateful` core is built now, not on body's first `events` read (NER-797).
            let viewModel = UserSignInViewModel(server: server)
            _ = viewModel.events
            return viewModel
        }())
        self._username = State(initialValue: username ?? "")
        self.replacesSignIn = username != nil
    }

    private var isSigningIn: Bool {
        viewModel.state == .signingIn
    }

    /// Upstream's iOS sign-in layout (`UserSignInView`, its `#else` branch): a `List` whose sign-in `Section` holds
    /// upstream's own username `TextField` and `SecureField(maskToggle: .enabled)` with the same modifiers
    /// (NER-980, owner fix round 5: the App Store Swiftfin fills both fields from the username). The Starkfin look
    /// comes from the list's styling only: hidden content background, the Starkfin background, row backgrounds,
    /// row insets and tint.
    var body: some View {
        List {
            Section {
                VStack(spacing: 24) {
                    StarkfinWordmark()
                        .padding(.top, 8)

                    Text(L10n.signInToServer(viewModel.server.name))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(StarkfinTheme.text)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            signInSection

            buttonsSection

            if !viewModel.publicUsers.isEmpty {
                publicUsersSection
            }

            if let disclaimer = viewModel.serverDisclaimer {
                Section {
                    Text(disclaimer)
                        .font(.footnote)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
                .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .starkfinBackground()
        .tint(StarkfinTheme.accent)
        .preferredColorScheme(.dark)
        .navigationTitle(L10n.signIn.localizedCapitalized)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton(disabled: isSigningIn) {
            router.dismiss()
        }
        .topBarTrailing {
            if isSigningIn || viewModel.background.is(.gettingPublicData) {
                ProgressView()
            }
        }
        .interactiveDismissDisabled(isSigningIn)
        .onReceive(viewModel.events, perform: handleEvent)
        .onFirstAppear {
            focusedTextField = username.isEmpty ? .username : .password
            viewModel.getPublicData()
        }
        .alert(
            L10n.duplicateUser,
            isPresented: Binding(
                get: { existingUser != nil },
                set: {
                    if !$0 {
                        existingUser = nil
                    }
                }
            ),
            presenting: existingUser
        ) { existingUser in
            Button(L10n.signIn) {
                saveExisting(existingUser, replace: false)
            }
            Button(L10n.replace) {
                saveExisting(existingUser, replace: true)
            }
            Button(L10n.dismiss, role: .cancel) {}
        } message: { existingUser in
            Text(L10n.duplicateUserSaved(existingUser.state.state.username))
        }
        // A wrong password, an unreachable server or a timeout in plain words (NER-803).
        .errorMessage(
            Binding(
                get: { viewModel.error.map(StarkfinSignInError.plain) },
                set: { viewModel.error = $0 }
            )
        )
    }

    /// Upstream's username and password fields, view for view and modifier for modifier (`UserSignInView`'s iOS
    /// `signInSection`); only the row background is Starkfin's.
    private var signInSection: some View {
        Section {
            TextField(L10n.username, text: $username)
                .autocorrectionDisabled()
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .focused($focusedTextField, equals: .username)
                .onSubmit {
                    focusedTextField = .password
                }

            SecureField(
                L10n.password,
                text: $password,
                maskToggle: .enabled
            ) {
                signIn()
            }
            .autocorrectionDisabled()
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .focused($focusedTextField, equals: .password)
        }
        .listRowBackground(StarkfinTheme.surface)
        // Nothing can be edited while signing in, as upstream disables its list (final review).
        .disabled(isSigningIn)
    }

    private var buttonsSection: some View {
        Section {
            if isSigningIn {
                Button(L10n.cancel, role: .cancel) {
                    viewModel.cancel()
                }
                .buttonStyle(StarkfinPillButtonStyle())
            } else {
                Button(L10n.signIn, action: signIn)
                    .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
                    .disabled(username.isEmpty)
            }

            if viewModel.isQuickConnectEnabled {
                Button(L10n.quickConnect) {
                    router.route(to: .quickConnect(client: viewModel.server.client) { secret in
                        await viewModel.signInQuickConnect(secret: secret)
                    })
                }
                .buttonStyle(StarkfinPillButtonStyle())
                .disabled(isSigningIn)
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var publicUsersSection: some View {
        Section {
            ForEach(viewModel.publicUsers) { user in
                Button {
                    username = user.name ?? ""
                    password = ""
                    focusedTextField = .password
                } label: {
                    HStack(spacing: 12) {
                        UserProfileImage(
                            userID: user.id,
                            source: user.profileImageSource(client: viewModel.server.client, maxWidth: 44)
                        )
                        .frame(width: 44, height: 44)

                        Text(user.name ?? .emptyDash)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(StarkfinTheme.text)

                        Spacer()
                    }
                }
                .buttonStyle(StarkfinPressableButtonStyle())
            }
        } header: {
            Text(L10n.publicUsers)
        }
        .listRowBackground(StarkfinTheme.surface)
        .disabled(isSigningIn)
    }

    private func signIn() {
        guard !username.isEmpty, !isSigningIn else { return }

        focusedTextField = nil
        viewModel.signIn(username: username, password: password)
    }

    private func handleEvent(_ event: UserSignInViewModel._Event) {
        switch event {
        case let .connected(user):
            guard let authenticationAction else {
                // Always set under `StarkfinPinHost`; if not, leave the screen idle rather than stuck signing in.
                Logger.swiftfin().error("Sign-in finished without a PIN prompt host")
                viewModel.cancel()
                return
            }

            // No local PIN at sign-in, as on the Apple TV: the new profile's screen offers one.
            viewModel.save(
                user: user,
                authenticationAction: (authenticationAction, LocalUserAccessPolicy.none, nil),
                evaluatedPolicyMap: .init(action: { $0 })
            )

        case let .existingUser(existingUser):
            if replacesSignIn {
                saveExisting(existingUser, replace: true)
            } else {
                self.existingUser = existingUser
            }

        case let .saved(user):
            if ProfileTypeRules.offersTypeChoiceOnSignIn(storedType: user.starkfinProfileType) {
                StarkfinProfileStore.markNew(userID: user.id)
            }

            Task { @MainActor in
                do {
                    try await userSessionManager.signIn(userID: user.id)
                    UIDevice.feedback(.success)
                    router.dismiss()
                } catch {
                    await viewModel.error(error)
                }
            }

            // After any password sign-in, quietly ask whether this account has a household. A household main is
            // asked about opening with the household PIN on the new-profile screen, or here when there's none.
            StarkfinHouseholdOpenPin.noteSignIn(user.id)
            let showsNewProfile = user.starkfinIsNewProfile
            Task { @MainActor in
                // The sheet has gone by the time the question is asked: use the app-root host's prompt.
                let authenticationAction = StarkfinRootPinAction.action ?? authenticationAction
                if showsNewProfile {
                    await StarkfinHouseholdStore.refresh(accountID: user.id)
                } else {
                    await StarkfinHouseholdOpenPin.askAfterSignIn(user, authenticationAction: authenticationAction)
                }
            }
        }
    }

    /// An account already on this device: its own PIN, as upstream's Replace asks, then its stored sign-in is kept
    /// or replaced.
    private func saveExisting(_ existingUser: UserSignInViewModel.UserStateDataPair, replace: Bool) {
        guard let authenticationAction else { return }

        let userState = existingUser.state.state
        viewModel.saveExisting(
            user: existingUser,
            replaceForAccessToken: replace,
            authenticationAction: (
                authenticationAction,
                userState.accessPolicy,
                userState.accessPolicy.authenticateReason(user: userState)
            ),
            evaluatedPolicyMap: .init(action: { $0 })
        )
    }
}
