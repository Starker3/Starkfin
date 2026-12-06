//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CollectionVGrid
import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

struct UserSignInView: View {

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
    private var accessPolicy: LocalUserAccessPolicy = .none
    @State
    private var existingUser: UserSignInViewModel.UserStateDataPair? = nil
    @State
    private var isPresentingExistingUser: Bool = false
    #if os(tvOS)
    // Starkfin: see the password field.
    @State
    private var isPasswordVisible: Bool = false
    #endif
    @State
    private var password: String = ""
    @State
    private var pinHint: String = ""
    @State
    private var username: String = ""

    #if os(tvOS)
    // Starkfin: signing a household main account in again replaces its stored sign-in (household profiles
    // spec 4).
    private var starkfinReplacesSignIn = false
    #endif

    @StateObject
    private var viewModel: UserSignInViewModel

    init(server: ServerState) {
        #if os(tvOS)
        // Starkfin: build the view model's lazy @Stateful core now, not on body's first `events` read, where its
        // `state`, `error` and `background` assignments published during a view update (NER-797).
        self._viewModel = StateObject(wrappedValue: {
            let viewModel = UserSignInViewModel(server: server)
            _ = viewModel.events
            return viewModel
        }())
        #else
        self._viewModel = StateObject(wrappedValue: UserSignInViewModel(server: server))
        #endif
    }

    #if os(tvOS)
    /// Starkfin: a household main account signing in again, its username filled in (household profiles spec 4).
    init(server: ServerState, starkfinUsername: String) {
        self.init(server: server)
        self._username = State(initialValue: starkfinUsername)
        self.starkfinReplacesSignIn = true
    }
    #endif

    private func handleEvent(_ event: UserSignInViewModel._Event) {
        switch event {
        case let .connected(user):
            guard let authenticationAction else { return }

            viewModel.save(
                user: user,
                authenticationAction: (
                    authenticationAction,
                    accessPolicy,
                    accessPolicy.createReason(
                        user: user.state.state
                    )
                ),
                evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
            )

        case let .existingUser(existingUser):
            #if os(tvOS)
            // Starkfin: signing in again replaces the stored sign-in, after the account's own PIN as Replace asks.
            if starkfinReplacesSignIn, let authenticationAction {
                let userState = existingUser.state.state
                viewModel.saveExisting(
                    user: existingUser,
                    replaceForAccessToken: true,
                    authenticationAction: (
                        authenticationAction,
                        userState.accessPolicy,
                        userState.accessPolicy.authenticateReason(user: userState)
                    ),
                    evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
                )
                return
            }
            #endif
            self.existingUser = existingUser
            self.isPresentingExistingUser = true

        case let .saved(user):
            #if os(tvOS)
            // Starkfin: a newly added profile, or one signed in again that isn't Full, chooses Full or
            // Restricted once signed in.
            if ProfileTypeRules.offersTypeChoiceOnSignIn(storedType: user.starkfinProfileType) {
                StarkfinProfileStore.markNew(userID: user.id)
            }
            #endif

            Task { @MainActor in
                do {
                    try await userSessionManager.signIn(userID: user.id)
                    UIDevice.feedback(.success)
                    router.dismiss()
                } catch {
                    await viewModel.error(error)
                }
            }

            #if os(tvOS)
            // Starkfin: after any password sign-in, quietly ask whether this account has a household
            // (household profiles spec 3). Nothing shows without Homestead. A household main is asked about
            // opening with the household PIN: on the new-profile screen, or here when there's none (fix round 1,
            // M2).
            StarkfinHouseholdOpenPin.noteSignIn(user.id)
            let showsNewProfile = user.starkfinIsNewProfile
            Task { @MainActor in
                if showsNewProfile {
                    await StarkfinHouseholdStore.refresh(accountID: user.id)
                } else {
                    await StarkfinHouseholdOpenPin.askAfterSignIn(user, authenticationAction: authenticationAction)
                }
            }
            #endif
        }
    }

    private func processEvaluatedPolicy(
        _ evaluatedPolicy: any EvaluatedLocalUserAccessPolicy
    ) -> any EvaluatedLocalUserAccessPolicy {
        if let pinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy {
            return PinEvaluatedUserAccessPolicy(
                pin: pinPolicy.pin,
                pinHint: pinHint
            )
        }

        return evaluatedPolicy
    }

    @ViewBuilder
    private func disclaimerText(_ disclaimer: String) -> some View {
        if let attributedString = try? AttributedString(
            markdown: disclaimer,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributedString)
        } else {
            Text(disclaimer)
        }
    }

    // MARK: - Sign In Section

    @ViewBuilder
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

            #if os(tvOS)
            // Starkfin: Show password reveals what was typed, so a long password can be checked
            // before signing in (NER-803). Focus runs username, password, Show password, Sign in.
            Group {
                if isPasswordVisible {
                    TextField(L10n.password, text: $password)
                } else {
                    SecureField(L10n.password, text: $password)
                }
            }
            .autocorrectionDisabled()
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .focused($focusedTextField, equals: .password)
            // Starkfin: the keyboard's Done signs in, as Sign In would (NER-797).
            .onSubmit {
                guard !username.isEmpty else { return }
                if case .signingIn = viewModel.state { return }

                focusedTextField = nil

                viewModel.signIn(
                    username: username,
                    password: password
                )
            }

            Button(
                isPasswordVisible ? "Hide password" : "Show password",
                systemImage: isPasswordVisible ? "eye.slash" : "eye"
            ) {
                isPasswordVisible.toggle()
            }
            #else
            SecureField(
                L10n.password,
                text: $password,
                maskToggle: .enabled
            ) {
                focusedTextField = nil

                viewModel.signIn(
                    username: username,
                    password: password
                )
            }
            .autocorrectionDisabled()
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .focused($focusedTextField, equals: .password)
            #endif
        } header: {
            Text(L10n.signInToServer(viewModel.server.name))
        } footer: {
            switch accessPolicy {
            case .requireDeviceAuthentication:
                Label(L10n.userDeviceAuthRequiredDescription, systemImage: "exclamationmark.circle.fill")
                    .labelStyle(.sectionFooterWithImage(imageStyle: .orange))

            case .requirePin:
                Label(L10n.userPinRequiredDescription, systemImage: "exclamationmark.circle.fill")
                    .labelStyle(.sectionFooterWithImage(imageStyle: .orange))

            case .none:
                EmptyView()
            }
        }

        if case .signingIn = viewModel.state {
            Button(role: .cancel) {
                viewModel.cancel()
            } label: {
                Text(L10n.cancel)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            #if os(iOS)
            .controlSize(.large)
            #endif
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .frame(maxHeight: 75)
        } else {
            Button {
                viewModel.signIn(
                    username: username,
                    password: password
                )
            } label: {
                Text(L10n.signIn)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(.starkfinDefaultAccent)
            #if os(iOS)
            .controlSize(.large)
            .listRowSeparator(.hidden)
            #endif
            .frame(maxHeight: 75)
            .disabled(username.isEmpty)
        }

        if viewModel.isQuickConnectEnabled {
            Section {
                Button {
                    router.route(
                        to: .quickConnect(
                            client: viewModel.server.client
                        ) { secret in
                            await viewModel.signInQuickConnect(secret: secret)
                        }
                    )
                } label: {
                    Text(L10n.quickConnect)
                        .frame(maxWidth: .infinity)
                }
                .listRowInsets(.zero)
                .listRowBackground(Color.clear)
                .fontWeight(.semibold)
                .backport
                .buttonStyle(.glassProminent.shadow(false))
                .tint(.starkfinDefaultAccent)
                #if os(iOS)
                .controlSize(.large)
                #endif
                #if os(iOS)
                .listRowSeparator(.hidden)
                #endif
                .disabled(viewModel.state == .signingIn)
            }
        }

        #if os(tvOS)
        // Starkfin: a visible way back (as well as the remote's Back button) to Who's Watching, which
        // offers Try again and Change server when no profile has signed in yet (NER-803).
        Button("Back") {
            router.dismiss()
        }
        .disabled(viewModel.state == .signingIn)
        #endif

        if let disclaimer = viewModel.serverDisclaimer {
            Section(L10n.disclaimer) {
                disclaimerText(disclaimer)
                    .font(.callout)
            }
        }
    }

    // MARK: - Public Users Section

    private var publicUsersSection: some View {
        Section(L10n.publicUsers) {
            if viewModel.publicUsers.isEmpty {
                Text(L10n.noPublicUsers)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                #if os(iOS)
                ForEach(viewModel.publicUsers) { user in
                    ChevronButton {
                        username = user.name ?? ""
                        password = ""
                        focusedTextField = .password
                    } label: {
                        HStack {
                            UserProfileImage(
                                userID: user.id,
                                source: user.profileImageSource(
                                    client: viewModel.server.client,
                                    maxWidth: 50
                                )
                            )
                            .frame(width: 50, height: 50)

                            Text(user.name ?? .emptyDash)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                        }
                    }
                }
                #else
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: EdgeInsets.itemSpacing),
                        count: 4
                    ),
                    spacing: EdgeInsets.itemSpacing
                ) {
                    ForEach(viewModel.publicUsers) { user in
                        UserButton(
                            user: user,
                            client: viewModel.server.client
                        ) {
                            username = user.name ?? ""
                            password = ""
                            focusedTextField = .password
                        }
                        .withViewContext(.isOverComplexContent)
                    }
                }
                #endif
            }
        }
        .disabled(viewModel.state == .signingIn)
    }

    private var contentView: some View {
        #if os(iOS)
        List {
            signInSection
            publicUsersSection
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton(disabled: viewModel.state == .signingIn) {
            router.dismiss()
        }
        .topBarTrailing {
            if viewModel.state == .signingIn || viewModel.background.is(.gettingPublicData) {
                ProgressView()
            }

            Button(L10n.security, systemImage: "gearshape.fill") {
                router.route(
                    to: .userSecurity(
                        pinHint: $pinHint,
                        accessPolicy: $accessPolicy
                    )
                )
            }
        }
        #else
        SplitLoginWindowView(
            isLoading: viewModel.state == .signingIn,
            backgroundImageSource: viewModel.server.splashScreenImageSource
        ) {
            signInSection
        } trailingContentView: {
            publicUsersSection
        }
        #endif
    }

    // MARK: - Body

    var body: some View {
        contentView
            .navigationTitle(L10n.signIn.localizedCapitalized)
            .interactiveDismissDisabled(viewModel.state == .signingIn)
            .onReceive(viewModel.events, perform: handleEvent)
            .onFirstAppear {
                focusedTextField = .username
                viewModel.getPublicData()
            }
            .alert(
                L10n.duplicateUser,
                isPresented: $isPresentingExistingUser,
                presenting: existingUser
            ) { existingUser in

                let userState = existingUser.state.state
                let existingUserAccessPolicy = userState.accessPolicy

                Button(L10n.signIn) {
                    viewModel.saveExisting(
                        user: existingUser,
                        replaceForAccessToken: false,
                        authenticationAction: (
                            authenticationAction!,
                            existingUserAccessPolicy,
                            existingUserAccessPolicy.authenticateReason(
                                user: userState
                            )
                        ),
                        evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
                    )
                }

                Button(L10n.replace) {
                    viewModel.saveExisting(
                        user: existingUser,
                        replaceForAccessToken: true,
                        authenticationAction: (
                            authenticationAction!,
                            existingUserAccessPolicy,
                            existingUserAccessPolicy.authenticateReason(
                                user: userState
                            )
                        ),
                        evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
                    )
                }

                Button(L10n.dismiss, role: .cancel) {}
            } message: { existingUser in
                Text(L10n.duplicateUserSaved(existingUser.state.state.username))
            }
            #if os(tvOS)
            // Starkfin: a wrong password, an unreachable server or a timeout in plain words (NER-803).
            .errorMessage(
                Binding(
                    get: { viewModel.error.map(StarkfinSignInError.plain) },
                    set: { viewModel.error = $0 }
                )
            )
            #else
            .errorMessage($viewModel.error)
            #endif
    }
}
