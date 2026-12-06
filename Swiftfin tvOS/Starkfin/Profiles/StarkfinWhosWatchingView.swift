//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import Defaults
import FactoryKit
import SwiftUI

/// Who's Watching (spec 5.6): the profiles stored for this server as round avatars, then
/// "Add profile" (upstream's sign-in sheet). My profile is in Settings.
/// Upstream's `SelectUserViewModel` does the storage and the PIN check, and
/// `localUserAuthenticationAction` asks for the PIN (`requirePin`).
/// With no server yet, it shows a Starkfin "Connect" panel that opens upstream's connect sheet.
/// With a server but no profiles yet, it offers sign-in again or Change server (NER-803).
struct StarkfinWhosWatchingView: View {

    private enum PanelButton: Hashable {
        case signIn
        case changeServer
    }

    private enum Layout {
        static let avatarSize: CGFloat = 220
        static let tileSpacing: CGFloat = 64
    }

    @Default(.selectUserServerSelection)
    private var serverSelection

    /// The profile lock (NER-935): while set, only the locked profile and Unlock show.
    @Default(.starkfinProfileLock)
    private var profileLock

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @FocusState
    private var isConnectFocused: Bool

    @FocusState
    private var focusedPanelButton: PanelButton?

    @Injected(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    @State
    private var expiredUsername: String?

    /// Set once sign-in has been opened from the no-profiles panel, so its button reads "Try again".
    @State
    private var hasOpenedSignIn = false

    /// The unlock prompt is open, so a second request doesn't open another (NER-935).
    @State
    private var isUnlocking = false

    @State
    private var serverPendingRemoval: ServerState?

    @State
    private var userPendingDelete: UserState?

    /// Starkfin household profiles: each account's household, by account id (household profiles spec 4).
    @State
    private var householdRecords: [String: HouseholdRecord] = StarkfinHouseholdStore.records()

    /// A household profile is opening: no other tile, Delete or Add profile responds until it's done, so two
    /// sign-ins never race (and a lock set by one isn't left under the other).
    @State
    private var isOpeningHousehold = false
    /// Add profile's choice (spec 4a): `nil` while it isn't shown.
    @State
    private var addProfileChoices: [AddProfileChoice]?
    @State
    private var addProfileHints: [String] = []
    @State
    private var addProfileServer: ServerState?
    /// The server whose accounts Homestead has answered for since this screen appeared, so Add profile decides on
    /// fresh records (owner, 16 Nov: a household's first profile, an account made non-admin).
    @State
    private var refreshedServerID: String?
    /// Add profile is waiting for that refresh: its tile shows a spinner.
    @State
    private var isCheckingAddProfile = false
    /// On screen, so a choice that arrives after the refresh wait isn't presented over another screen.
    @State
    private var isOnScreen = false

    #if DEBUG
    /// QA only (household plan D8): `-StarkfinQAServer`, applied once.
    @State
    private var hasAppliedQAServer = false
    @State
    private var qaConnection: ConnectToServerViewModel?
    @State
    private var qaConnectionEvents: AnyCancellable?
    #endif

    /// Its `@Stateful` core is built here rather than lazily by the first `events` read in `body`: building it
    /// assigns `state`, `error` and `background`, three "Publishing changes from within view updates"
    /// warnings at every launch (NER-797).
    @StateObject
    private var viewModel: SelectUserViewModel = {
        let viewModel = SelectUserViewModel()
        _ = viewModel.events
        return viewModel
    }()

    private let canDeleteProfiles: Bool
    private let currentUserID: String?
    private let onSelectCurrentUser: (() -> Void)?

    /// - Parameters:
    ///   - canDeleteProfiles: whether long-press offers delete (a Full profile's session). A PIN-protected
    ///     profile asks for its PIN first. The last Full profile is never offered.
    ///   - currentUserID: the signed-in profile, when shown from the sidebar. It can't be deleted here.
    ///   - onSelectCurrentUser: runs when that profile is chosen again, instead of signing in.
    init(
        canDeleteProfiles: Bool = false,
        currentUserID: String? = nil,
        onSelectCurrentUser: (() -> Void)? = nil
    ) {
        self.canDeleteProfiles = canDeleteProfiles
        self.currentUserID = currentUserID
        self.onSelectCurrentUser = onSelectCurrentUser
    }

    /// The signed-in user's server, else the one picked in upstream's server menu, else the first.
    private var server: ServerState? {
        let servers = viewModel.servers.keys

        if let currentServerID = userSessionManager.currentSession?.server.id,
           let current = servers.first(where: { $0.id == currentServerID })
        {
            return current
        }

        return serverSelection.server(from: servers) ?? servers.first
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
            case .initial, .loading:
                ProgressView()

            case .content:
                // Starkfin profile lock: signed out (an expired sign-in), only the locked profile, and Unlock. The
                // sidebar's page only shows once the lock has ended, as the sidebar asks for the PIN first (NER-935).
                if profileLock != nil, currentUserID == nil {
                    lockedProfiles(lockedProfile)
                } else if let server {
                    if viewModel.servers[server]?.isEmpty ?? true {
                        noProfilesPanel(on: server)
                    } else {
                        profiles(on: server)
                    }
                } else {
                    connectPanel
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onFirstAppear {
            // Starkfin household profiles: accounts from before the household PIN switch keep what they ask for
            // today, quietly (owner, 15 Nov).
            StarkfinHouseholdOpenPin.migrateAll()

            // Starkfin profile lock: a lock whose profile is gone, or with no way out left, ends here (NER-935).
            _ = StarkfinProfileLockStore.activeLock()

            viewModel.getServers()
        }
        // Only the signed-out screen, where a 401 sign-out lands, shows the notice. It's read at every sign-out, not
        // only when this screen is first shown (NER-945): a 401 straight after a profile opens can sign out before
        // this screen has gone, so it stays, and the notice was left unread with nothing said. The first value is
        // the state when this screen is shown.
        .onReceive(userSessionManager.$state) { state in
            guard currentUserID == nil, state == .signedOut, let username = StarkfinSessionExpiryNotice.consume() else {
                return
            }

            expiredUsername = username
        }
        .onReceive(viewModel.events) { event in
            switch event {
            case let .signedIn(user):
                Task { @MainActor in
                    do {
                        try await userSessionManager.signIn(userID: user.id)
                        UIDevice.feedback(.success)
                    } catch {
                        await viewModel.error(error)
                    }
                }

            case .error:
                UIDevice.feedback(.error)
            }
        }
        .onAppear {
            isOnScreen = true
        }
        .onDisappear {
            isOnScreen = false
        }
        .onNotification(.didConnectToServer) { server in
            viewModel.background.getServers()
            serverSelection = .server(id: server.id)
        }
        .onNotification(.didChangeServerConnection) { _ in
            viewModel.background.getServers()
        }
        .onNotification(.didDeleteServer) { _ in
            viewModel.background.getServers()
        }
        .onNotification(.starkfinDidDeleteProfile) { _ in
            // Starkfin profile lock: the locked profile deleted (a household profile removed on another
            // device, Part 1 M6) ends the lock, so the screen isn't left with only Unlock (R3).
            _ = StarkfinProfileLockStore.activeLock()
            viewModel.background.getServers()
        }
        // Starkfin household profiles: the cache draws at once, then every account is asked again, quietly
        // (household profiles spec 3, plan D7).
        .task(id: server?.id) {
            householdRecords = StarkfinHouseholdStore.records()

            if let serverID = server?.id {
                await StarkfinHouseholdStore.refreshAll(serverID: serverID)
                refreshedServerID = serverID
            }
        }
        .onNotification(.starkfinHouseholdDidChange) { _ in
            // Starkfin profile lock: a refresh or a refused sign-in may have taken the last way out (R3, final
            // review I3). The locked screen then clears itself.
            _ = StarkfinProfileLockStore.activeLock()
            householdRecords = StarkfinHouseholdStore.records()
            viewModel.background.getServers()
        }
        #if DEBUG
        .task(id: viewModel.state == .content) {
            guard viewModel.state == .content else { return }

            applyQAServer()
        }
        #endif
        .alert(
            L10n.delete,
            isPresented: Binding(
                get: { userPendingDelete != nil },
                set: {
                    if !$0 {
                        userPendingDelete = nil
                    }
                }
            ),
            presenting: userPendingDelete
        ) { user in
            Button(L10n.delete, role: .destructive) {
                // `UserState.delete` clears its PIN to leave flag, and turns PIN to leave off everywhere for
                // a Full profile with a PIN (NER-935).
                viewModel.deleteUsers([user])
                UIDevice.feedback(.success)
            }
        } message: { user in
            // Starkfin household profiles: removing a main account names the profiles that go with it (spec 7).
            Text(verbatim: HouseholdCopy.removeMainMessage(
                main: user.username,
                profileNames: StarkfinHouseholdRemoval.householdProfileNames(of: user)
            ) ?? L10n.deleteUserSingleConfirmation(user.username))
        }
        .alert(
            "Signed out",
            isPresented: Binding(
                get: { expiredUsername != nil },
                set: {
                    if !$0 {
                        expiredUsername = nil
                    }
                }
            ),
            presenting: expiredUsername
        ) { _ in
            Button(L10n.ok, role: .cancel) {}
        } message: { username in
            // Starkfin profile lock: no Add profile while locked, so the message doesn't point to it (NER-935).
            Text(verbatim: ProfileLockRules.expiredSignInMessage(username: username, isLocked: profileLock != nil))
        }
        .alert(
            "Change server",
            isPresented: Binding(
                get: { serverPendingRemoval != nil },
                set: {
                    if !$0 {
                        serverPendingRemoval = nil
                    }
                }
            ),
            presenting: serverPendingRemoval
        ) { server in
            Button("Change server", role: .destructive) {
                // Upstream's delete, as in its Edit Server screen. The server has no profiles here, so
                // nothing else is lost. `.didDeleteServer` reloads, and the Connect panel shows.
                ServerConnectionViewModel(server: server).delete()
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: { server in
            Text(verbatim: "Forget \(server.name) on this Apple TV, so you can connect to a server again?")
        }
        .errorMessage($viewModel.error)
        // Household profiles (spec 4a): a new profile in a household, or another account's sign-in.
        .confirmationDialog(
            HouseholdCopy.addProfile,
            isPresented: Binding(
                get: { addProfileChoices != nil },
                set: { isPresented in
                    if !isPresented {
                        addProfileChoices = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: addProfileChoices
        ) { choices in
            ForEach(choices) { choice in
                Button(choice.title) {
                    if let server = addProfileServer {
                        chooseAddProfile(choice, server: server)
                    }
                }
            }

            Button(L10n.cancel, role: .cancel) {}
        } message: { _ in
            if !addProfileHints.isEmpty {
                Text(verbatim: addProfileHints.joined(separator: "\n"))
            }
        }
    }

    // MARK: - Profiles

    private func profiles(on server: ServerState) -> some View {
        // Only a Full profile's Who's Watching offers delete; the summaries read the keychain, so skip them otherwise.
        // Household profiles never count towards the last Full profile (ruling P6): the main account is the Full one.
        let summaries = canDeleteProfiles
            ? StarkfinProfileStore.typeRuleSummaries
            : []
        let users = viewModel.servers[server] ?? []
        // Starkfin household profiles: each household's profiles follow its main account; without Homestead this is
        // `users`, as before (household profiles spec 4, owner rule 1).
        let tiles = HouseholdRules.tiles(stored: StarkfinHouseholdStore.storedProfiles(users), records: householdRecords)
        let mainsToSignInAgain = users.filter { householdRecords[$0.id]?.needsSignInAgain == true }

        return VStack(spacing: 72) {
            StarkfinWordmark()

            Text("Who's Watching?")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.text)

            VStack(spacing: 24) {
                HStack(alignment: .top, spacing: Layout.tileSpacing) {
                    ForEach(tiles) { tile in
                        switch tile {
                        case let .stored(id):
                            if let user = users.first(where: { HouseholdRules.sameID($0.id, id) }) {
                                profileButton(
                                    user,
                                    server: server,
                                    canDelete: canDeleteProfiles
                                        && ProfileTypeRules.canDelete(user.id, in: summaries, currentUserID: currentUserID)
                                        && !StarkfinHouseholdRemoval.hasSignedInHouseholdProfile(user) // Starkfin household
                                )
                            }

                        case let .household(householdTile):
                            householdButton(householdTile, server: server)
                        }
                    }

                    addProfileButton(server: server)
                }
                // Room for the focused tile to grow without clipping.
                .padding(.vertical, 30)
                .padding(.horizontal, 80)
                .scrollIfLargerThanContainer(axes: .horizontal)
                .scrollClipDisabled()
                .focusSection()

                ForEach(mainsToSignInAgain, id: \.id) { main in
                    Text(verbatim: HouseholdCopy.signInAgain(main: main.username))
                        .font(.callout)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
            }
        }
    }

    private func profileButton(_ user: UserState, server: ServerState, canDelete: Bool) -> some View {
        Button {
            select(user)
        } label: {
            StarkfinProfileTile(title: user.username, size: Layout.avatarSize) {
                // Starkfin household profiles: the lock badge whenever opening the tile asks for a PIN, from the
                // same rule as its prompt: a household main only with its switch on, any other account with its
                // PIN on this TV (owner, 15 Nov). Reads `householdRecords`, so it follows a refresh.
                ZStack(alignment: .bottomTrailing) {
                    StarkfinAvatar(user: user, server: server, size: Layout.avatarSize)

                    if HouseholdOpenPinRules.asksPinOnOpen(
                        record: householdRecords[user.id],
                        isAdministrator: user.data.policy?.isAdministrator == true,
                        isHouseholdProfile: user.starkfinIsHouseholdProfile,
                        hasLocalPin: user.starkfinHasPin,
                        switchOn: user.starkfinOpensWithPin
                    ) {
                        StarkfinLockBadge(size: Layout.avatarSize)
                    }
                }
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .if(canDelete) { button in
            button.contextMenu {
                Button(L10n.delete, role: .destructive) {
                    requestDelete(user)
                }
            }
        }
    }

    // MARK: - Household profiles (household profiles spec 4)

    /// A household profile's tile. Its long-press menu has no Delete, only a note on where they're managed
    /// (spec 7).
    private func householdButton(_ tile: HouseholdTile, server: ServerState) -> some View {
        let mainName = StarkfinProfileStore.users.first { HouseholdRules.sameID($0.id, tile.mainID) }?.username ?? ""

        return Button {
            selectHousehold(tile, server: server)
        } label: {
            StarkfinProfileTile(title: tile.name, size: Layout.avatarSize) {
                StarkfinHouseholdAvatar(tile: tile, size: Layout.avatarSize)
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .if(canDeleteProfiles) { button in
            button.contextMenu {
                Button(HouseholdCopy.manageFromMain(main: mainName)) {}
                    .disabled(true)
            }
        }
    }

    /// Opens through `/switch` with the main account's sign-in. An unavailable profile, or a refused main
    /// sign-in, opens the main account's sign-in with its username filled in. The signed-in profile chosen
    /// again behaves as any other (ruling P2): no PIN and no `/switch`.
    private func selectHousehold(_ tile: HouseholdTile, server: ServerState) {
        // While Add profile waits for the household check, no tile responds, so nothing opens under it (review M1).
        guard !isOpeningHousehold, !isCheckingAddProfile else { return }

        if let currentUserID, HouseholdRules.sameID(tile.profileID, currentUserID) {
            onSelectCurrentUser?()
            return
        }
        guard tile.isAvailable else {
            signInAgain(mainID: tile.mainID, server: server)
            return
        }

        isOpeningHousehold = true

        Task { @MainActor in
            defer { isOpeningHousehold = false }

            do {
                try await StarkfinHouseholdOpener.open(
                    tile,
                    server: server,
                    authenticationAction: authenticationAction,
                    userSessionManager: userSessionManager
                )
                UIDevice.feedback(.success)
            } catch is CancellationError {
                return
            } catch StarkfinHouseholdOpenError.mainSignInNeeded {
                signInAgain(mainID: tile.mainID, server: server)
            } catch {
                await viewModel.error(error)
            }
        }
    }

    private func signInAgain(mainID: String, server: ServerState) {
        guard let main = StarkfinProfileStore.users.first(where: { HouseholdRules.sameID($0.id, mainID) }) else { return }

        // While a household profile is locked, the main account's password sign-in would leave the lock without
        // unlocking it: only the message shows, so Unlock comes first.
        if profileLock != nil {
            Task { @MainActor in
                await viewModel.error(StarkfinHouseholdOpenError.mainSignInNeeded(mainUsername: main.username))
            }
            return
        }

        router.route(to: .starkfinSignInAgain(server: server, username: main.username))
    }

    /// With no household main account on this TV, or no Homestead, Add profile goes straight to the sign-in,
    /// as before (spec 4a, owner rule 1).
    private func addProfile(server: ServerState) {
        guard !isOpeningHousehold, !isCheckingAddProfile else { return }
        guard refreshedServerID == server.id else {
            // The quiet check from this screen appearing hasn't answered yet: ask again and wait for it, at most
            // the list timeout (`HomesteadClient.listTimeout`), so the choice isn't made on a stale record.
            isCheckingAddProfile = true

            Task { @MainActor in
                defer { isCheckingAddProfile = false }

                await StarkfinHouseholdStore.refreshAll(serverID: server.id)
                refreshedServerID = server.id
                householdRecords = StarkfinHouseholdStore.records()

                // Gone from the screen, or a profile opening meanwhile: nothing is presented.
                guard isOnScreen, !isOpeningHousehold else { return }

                showAddProfile(server: server)
            }
            return
        }

        showAddProfile(server: server)
    }

    private func showAddProfile(server: ServerState) {
        let inputs = StarkfinHouseholdAddProfile.inputs(serverID: server.id)

        guard let choices = HouseholdFormRules.addProfileChoices(inputs) else {
            router.route(to: .userSignIn(server: server))
            return
        }

        addProfileHints = HouseholdFormRules.addProfileHints(inputs)
        addProfileServer = server
        addProfileChoices = choices
    }

    /// A new household profile needs the main account's PIN first, if it has one, under the same wrong-PIN
    /// limit as opening it. Then comes the form, which opens the profile once it's created (spec 4a).
    private func chooseAddProfile(_ choice: AddProfileChoice, server: ServerState) {
        guard !isOpeningHousehold, !isCheckingAddProfile else { return }

        switch choice {
        case .signIn:
            router.route(to: .userSignIn(server: server))

        case let .newHouseholdProfile(mainID, _, isAvailable):
            guard isAvailable else {
                signInAgain(mainID: mainID, server: server)
                return
            }
            guard let main = StarkfinProfileStore.users.first(where: { HouseholdRules.sameID($0.id, mainID) }) else { return }

            isOpeningHousehold = true

            Task { @MainActor in
                defer { isOpeningHousehold = false }

                do {
                    // Outside Settings: always asked, with no PIN grace (owner, 16 Nov).
                    let masterPin = try await StarkfinPinGrace.alwaysAsking {
                        try await StarkfinHouseholdManager.masterPin(
                            of: main,
                            reason: HouseholdCopy.mainPinToAdd(main: main.username),
                            authenticationAction: authenticationAction
                        )
                    }
                    router.route(to: .starkfinHouseholdNewProfile(mainID: main.id, masterPin: masterPin, opensAfterCreate: true))
                } catch {
                    guard !starkfinIsCancellation(error) else { return }

                    await viewModel.error(error)
                }
            }
        }
    }

    #if DEBUG
    /// QA only (household plan D8): `-StarkfinQAServer <name or URL>` shows that stored server, or connects to
    /// the URL, since the QA runner can't type a colon.
    private func applyQAServer() {
        guard !hasAppliedQAServer, let wanted = StarkfinHouseholdQA.server else { return }

        hasAppliedQAServer = true

        if let match = viewModel.servers.keys.first(where: {
            $0.name.localizedCaseInsensitiveContains(wanted) || $0.effectiveServerURL
                .absoluteString
                .localizedCaseInsensitiveContains(wanted)
        }) {
            serverSelection = .server(id: match.id)
            return
        }

        let connection = ConnectToServerViewModel()
        qaConnection = connection
        qaConnectionEvents = connection.events.sink { event in
            if case let .connected(server) = event {
                Notifications[.didConnectToServer].post(server)
            }
        }
        connection.connect(url: wanted)
    }
    #endif

    private func addProfileButton(server: ServerState) -> some View {
        Button {
            addProfile(server: server)
        } label: {
            StarkfinProfileTile(title: "Add profile", size: Layout.avatarSize) {
                // A spinner while Add profile waits for the household check (owner, 16 Nov).
                ZStack {
                    symbolArtwork("plus")
                        .opacity(isCheckingAddProfile ? 0 : 1)

                    if isCheckingAddProfile {
                        ProgressView()
                    }
                }
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
    }

    /// Add profile's and Unlock's round artwork: a symbol on the surface colour, ringed.
    private func symbolArtwork(_ systemName: String) -> some View {
        ZStack {
            Circle()
                .fill(StarkfinTheme.surface)
            Circle()
                .strokeBorder(StarkfinTheme.border, lineWidth: 2)
            Image(systemName: systemName)
                .font(.system(size: Layout.avatarSize * 0.3, weight: .semibold))
                .foregroundStyle(StarkfinTheme.dimText)
        }
    }

    /// Upstream's flow: authenticate per the stored policy (`requirePin` asks for the PIN, which submits
    /// at its stored length), then the view model checks the PIN and sends `.signedIn`. The wrong-PIN
    /// limit (`StarkfinPinLimit`) skips the prompt during a wait and counts the PIN before the view model.
    private func select(_ user: UserState) {
        // Starkfin household profiles: nothing else signs in while a household profile opens (it covers the
        // locked tile too, which also uses this). Nor while Add profile waits for the household check (review M1).
        guard !isOpeningHousehold, !isCheckingAddProfile else { return }

        if user.id == currentUserID {
            onSelectCurrentUser?()
            return
        }

        // Starkfin profile lock: signed out (an expired sign-in), the locked profile signs straight back in,
        // without its own PIN, as at launch (ruling R4, NER-935). The lock stays.
        if user.id == profileLock?.profileID {
            // Starkfin household profiles: a locked household profile opens through `/switch`, with its PIN if
            // it has one, since the server asks for it (household plan D2).
            if user.starkfinIsHouseholdProfile {
                guard let tile = StarkfinHouseholdStore.tile(forProfileID: user.id, serverID: user.serverID),
                      let server = StarkfinHouseholdStore.server(for: user)
                else {
                    Task { @MainActor in
                        await viewModel.error(StarkfinHouseholdOpenError.message(HouseholdCopy.cannotOpenHere))
                    }
                    return
                }

                selectHousehold(tile, server: server)
                return
            }

            Task { @MainActor in
                do {
                    try await userSessionManager.signIn(userID: user.id)
                    UIDevice.feedback(.success)
                } catch {
                    await viewModel.error(error)
                }
            }
            return
        }

        Task { @MainActor in
            do {
                guard let authenticationAction else { return }

                // Starkfin household profiles: a household main with this TV's switch off opens without a PIN.
                // The view model's own check is handed the PIN this TV holds (owner, 15 Nov).
                if user.starkfinOpensWithoutPin {
                    await viewModel.signIn(user, pin: user.starkfinStoredPinForOpening)
                    return
                }

                // Starkfin household profiles: a household main account's PIN is checked on the server and the
                // PIN on this TV follows it, so the view model's own check agrees (owner, 15 Nov). Opening a profile
                // always asks, with no PIN grace (owner, 16 Nov).
                if let pin = try await StarkfinPinGrace.alwaysAsking({
                    try await StarkfinHouseholdMainPin.confirmIfFollowsServer(
                        user,
                        reason: nil,
                        authenticationAction: authenticationAction
                    )
                }) {
                    await viewModel.signIn(user, pin: pin)
                    return
                }

                try StarkfinPinLimit.checkNotLockedOut(user)

                let evaluatedPolicy = try await authenticationAction(
                    policy: user.accessPolicy,
                    reason: user.starkfinOpenPinReason,
                    pinPrompt: .existing(user)
                )
                let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin ?? ""

                try StarkfinPinLimit.verifyOwnPin(pin, for: user)
                // A leftover PIN that isn't 4 digits says so (NER-1041).
                StarkfinLegacyPin.usedOwnPin(pin, of: user)

                await viewModel.signIn(user, pin: pin)
            } catch is CancellationError {
                return
            } catch {
                await viewModel.error(error)
            }
        }
    }

    /// The signed-in profile passes the one gate first, as Settings > Profiles' Delete does
    /// (`StarkfinHouseholdGate`, NER-1007): a household main gives its household PIN whatever its open switch
    /// says, any other Full profile its own PIN when it has one. Then a protected profile must pass its own check
    /// (the PIN, verified like `SelectUserViewModel` and under the same wrong-PIN limit as signing in) before the
    /// delete confirmation shows.
    private func requestDelete(_ user: UserState) {
        guard !isOpeningHousehold, !isCheckingAddProfile else { return }

        Task { @MainActor in
            do {
                try await StarkfinHouseholdGate.confirm(
                    .deleteProfile,
                    reason: "Enter your PIN to delete \(user.username)",
                    authenticationAction: authenticationAction
                )

                // Starkfin household profiles: a household main account with a PIN on the server is asked for it,
                // even before this TV has it (owner, 15 Nov).
                guard user.accessPolicy != .none || StarkfinHouseholdMainPin.serverMain(of: user) != nil else {
                    userPendingDelete = user
                    return
                }
                guard let authenticationAction else { return }

                if try await StarkfinPinGrace.alwaysAsking({
                    try await StarkfinHouseholdMainPin.confirmIfFollowsServer(
                        user,
                        reason: nil,
                        authenticationAction: authenticationAction
                    )
                }) != nil {
                    userPendingDelete = user
                    return
                }

                try StarkfinPinLimit.checkNotLockedOut(user)

                let evaluatedPolicy = try await authenticationAction(
                    policy: user.accessPolicy,
                    reason: user.starkfinOpenPinReason,
                    pinPrompt: .existing(user)
                )
                let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin ?? ""

                try StarkfinPinLimit.verifyOwnPin(pin, for: user)

                userPendingDelete = user
            } catch is CancellationError {
                return
            } catch {
                await viewModel.error(error)
            }
        }
    }

    // MARK: - Locked (NER-935)

    /// The locked profile and its server, when they're stored on this Apple TV.
    private var lockedProfile: (user: UserState, server: ServerState)? {
        guard let profileLock else { return nil }

        for (server, users) in viewModel.servers {
            if let user = users.first(where: { $0.id == profileLock.profileID }) {
                return (user, server)
            }
        }
        return nil
    }

    /// Signed out while a profile is locked: only that profile, which signs back in, and Unlock. With its server
    /// gone (`nil`), only Unlock shows.
    private func lockedProfiles(_ locked: (user: UserState, server: ServerState)?) -> some View {
        VStack(spacing: 72) {
            StarkfinWordmark()

            Text("Who's Watching?")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.text)

            HStack(alignment: .top, spacing: Layout.tileSpacing) {
                if let locked {
                    profileButton(locked.user, server: locked.server, canDelete: false)
                }

                Button {
                    unlock()
                } label: {
                    StarkfinProfileTile(title: "Unlock", size: Layout.avatarSize) {
                        symbolArtwork("lock.open.fill")
                    }
                }
                .buttonStyle(StarkfinPressableButtonStyle())
            }
            // Room for the focused tile to grow without clipping.
            .padding(.vertical, 30)
            .padding(.horizontal, 80)
            // As `profiles(on:)`, so the page doesn't move when Unlock shows every profile.
            .scrollIfLargerThanContainer(axes: .horizontal)
            .scrollClipDisabled()
            .focusSection()
        }
    }

    /// The right PIN ends the lock, and the whole of Who's Watching shows in place. Cancel stays.
    private func unlock() {
        guard !isUnlocking else { return }

        isUnlocking = true

        Task { @MainActor in
            defer { isUnlocking = false }

            do {
                try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)

                StarkfinProfileLockStore.end()
                UIDevice.feedback(.success)
            } catch is CancellationError {
                return
            } catch {
                await viewModel.error(error)
            }
        }
    }

    // MARK: - No profiles yet

    /// A server is saved but no profile has signed in. Sign in again, or forget the server so a wrong
    /// address can be fixed on the Connect screen. The address shows so a typo can be spotted.
    private func noProfilesPanel(on server: ServerState) -> some View {
        VStack(spacing: 48) {
            StarkfinWordmark(height: 96)

            VStack(spacing: 12) {
                Text(L10n.signInToServer(server.name))
                    .font(.headline)
                    .foregroundStyle(StarkfinTheme.text)

                Text(verbatim: server.effectiveServerURL.absoluteString)
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.dimText)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 900)

            HStack(spacing: 40) {
                Button {
                    hasOpenedSignIn = true
                    router.route(to: .userSignIn(server: server))
                } label: {
                    Label(hasOpenedSignIn ? "Try again" : L10n.signIn, systemImage: "person.crop.circle")
                }
                .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: focusedPanelButton == .signIn, isProminent: true))
                .buttonStyle(StarkfinPressableButtonStyle())
                .focused($focusedPanelButton, equals: .signIn)

                Button {
                    serverPendingRemoval = server
                } label: {
                    Label("Change server", systemImage: "server.rack")
                }
                .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: focusedPanelButton == .changeServer))
                .buttonStyle(StarkfinPressableButtonStyle())
                .focused($focusedPanelButton, equals: .changeServer)
            }
            .focusSection()
        }
    }

    // MARK: - Connect

    private var connectPanel: some View {
        VStack(spacing: 48) {
            StarkfinWordmark(height: 96)

            Text(L10n.connectToJellyfinServerStart)
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(StarkfinTheme.text)
                .frame(maxWidth: 600)

            Button {
                router.route(to: .connectToServer)
            } label: {
                Label(L10n.connect, systemImage: "server.rack")
            }
            .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isConnectFocused, isProminent: true))
            .buttonStyle(StarkfinPressableButtonStyle())
            .focused($isConnectFocused)
        }
    }
}
