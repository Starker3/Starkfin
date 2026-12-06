//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import KeychainSwift
import Logging

extension Container {

    var userSessionManager: Factory<UserSessionManager> {
        self { UserSessionManager() }
            .singleton
    }

    var currentUserSession: Factory<UserSession?> {
        self { self.userSessionManager().currentSession }
            .cached
    }
}

final class UserSessionManager: ObservableObject {

    enum State: Equatable {

        case initial
        case signedOut
        case signedIn
    }

    enum SignOutReason {

        case backgroundTimeout
        case explicit
        #if os(tvOS)
        /// Starkfin: the server rejected the token (HTTP 401).
        case sessionExpired
        #elseif os(iOS)
        /// Starkfin for iOS: as on tvOS (`StarkfinSessionExpiryDelegate`).
        case sessionExpired
        #endif
    }

    enum AuthenticationError: Error {

        case missingAuthenticationAction
    }

    @Injected(\.keychainService)
    private var keychain: KeychainSwift

    @Published
    private(set) var state: State = .initial

    @Published
    private(set) var currentSession: UserSession?

    @Published
    private(set) var pendingDeepLink: DeepLink?

    let routePublisher = PassthroughSubject<NavigationRoute, Never>()

    var cancellables = Set<AnyCancellable>()

    let logger = Logger.swiftfin()

    @Injected(\.mediaPlayerManager)
    private(set) var mediaPlayerManager

    @MainActor
    private var sessionTransition: (id: UUID, task: Task<Void, Never>)?

    #if os(tvOS)
    /// Starkfin: armed by each background, used up by the first foreground or deep link after it, so only
    /// a return from the background can re-prompt Who's Watching (review S1).
    @MainActor
    var starkfinInactivityCheck = InactivityCheck()
    #elseif os(iOS)
    /// Starkfin for iOS: as on tvOS (`StarkfinInactivity`).
    @MainActor
    var starkfinInactivityCheck = InactivityCheck()
    #endif

    @MainActor
    var hasActivePlayback: Bool {
        mediaPlayerManager.hasActivePlayback
    }

    init() {
        setupObservations()
    }

    @MainActor
    func start() async {
        guard state == .initial else { return }

        do {
            #if os(tvOS)
            // Starkfin: Who's Watching on every launch (spec 5.6), unless a profile is locked: then straight
            // into it, without its own PIN (NER-935). A lock whose profile is gone ends.
            // A deep link (cold launch via URL) is already signing in: let it finish.
            guard sessionTransition == nil else { return }

            Defaults[.lastSignedInUserID] = StarkfinProfileLockStore.launchSignInState()
            #else
            // Starkfin for iOS: Who's Watching on every launch, unless a profile is locked or this device opens
            // straight into a profile (iOS foundation spec 2, NER-956). A deep link (cold launch via URL) is already
            // signing in: let it finish.
            guard sessionTransition == nil else { return }

            let starkfinLaunchState = StarkfinOpenStraightInto.launchSignInState()
            Defaults[.lastSignedInUserID] = starkfinLaunchState
            #endif

            try await updateCurrentSession(with: resolveStoredSession())
            #if os(iOS)
            // Starkfin for iOS: once it's open, as when it's picked on Who's Watching: a Restricted profile with PIN
            // to leave on locks (NER-935). A lock in force is left alone.
            if case let .signedIn(userID) = starkfinLaunchState, currentSession != nil {
                StarkfinProfileLockStore.startIfNeeded(signedInUserID: userID)
            }
            #endif
        } catch {
            logger.error(
                "Unable to restore launch session",
                metadata: ["error": .string(error.localizedDescription)]
            )

            await updateCurrentSession(with: nil)
        }
    }

    @MainActor
    func signIn(userID: String) async throws {
        #if os(tvOS)
        // Starkfin: a household profile signs in only straight after `/switch` opened it, never with a stored
        // sign-in (household profiles owner rule 2, plan D2).
        try StarkfinHouseholdOpener.checkMaySignIn(userID: userID)
        #elseif os(iOS)
        // Starkfin for iOS: a household profile signs in only straight after `/switch` opened it (owner rule 2).
        try StarkfinHouseholdOpener.checkMaySignIn(userID: userID)
        #endif

        Defaults[.lastSignedInUserID] = .signedIn(userID: userID)
        // Starkfin (Apple TV and iOS): when the chosen profile's stored record has gone, the profile that was open
        // stays open, so the stored sign-in names it again instead of "signed out" (NER-1022). Otherwise a real
        // expired sign-in on it could be ignored, and its settings would be read from the signed-out suite.
        let resolvedSession: UserSession?
        do {
            resolvedSession = try resolveStoredSession()
        } catch {
            let openUserID = FailedSignInRules.signedInUserID(afterFailureWithOpenProfile: currentSession?.user.id)
            Defaults[.lastSignedInUserID] = openUserID.map { .signedIn(userID: $0) } ?? .signedOut
            throw error
        }
        await updateCurrentSession(with: resolvedSession)

        #if os(tvOS)
        // Starkfin: signing in to a Restricted profile with PIN to leave on locks it, however it was picked:
        // Who's Watching, Add profile or a play link (NER-935, ruling R2).
        StarkfinProfileLockStore.startIfNeeded(signedInUserID: userID)
        #elseif os(iOS)
        // Starkfin for iOS: a Restricted profile with PIN to leave on locks when it signs in, however it was picked:
        // Who's Watching, Add profile or a link (NER-935, ruling R2).
        StarkfinProfileLockStore.startIfNeeded(signedInUserID: userID)
        #endif

        Task {
            await refreshServerInformationIfNeeded(reason: .explicitSignIn)
        }
    }

    @MainActor
    func signOut(reason: SignOutReason) async {
        guard currentSession != nil || sessionTransition != nil else { return }

        Defaults[.lastSignedInUserID] = .signedOut
        await updateCurrentSession(with: nil)

        logger.info(
            "Signed out current user",
            metadata: ["reason": .string(String(describing: reason))]
        )
    }

    @MainActor
    private func stopActivePlayback() async {
        mediaPlayerManager.stop()
    }

    @MainActor
    func scheduleServerConnectionResolution() {
        currentSession?.serverConnectionManager.scheduleConnectionResolution()
    }

    @MainActor
    func handleOpenURL(
        _ url: URL,
        authenticationAction: LocalUserAuthenticationAction
    ) async {
        guard let deepLink = DeepLink(url) else { return }

        #if os(tvOS)
        // Starkfin: a link that brings the app back after the inactivity threshold signs out first, as
        // `appWillEnterForeground` would (whichever runs first), so the link's profile then signs in as from
        // Who's Watching, PIN included. Restamped so the other doesn't sign that profile out again.
        // A link while the app is already in front doesn't re-prompt (`starkfinInactivityCheck`).
        if starkfinShouldShowWhosWatching() {
            await signOut(reason: .backgroundTimeout)
            Defaults[.backgroundTimeStamp] = .now
        }

        // Starkfin: a sign-out or sign-in still being applied (Switch Profile, the foreground's re-prompt)
        // decides who is signed in, so wait for it before comparing with the link's profile (review S2).
        await sessionTransition?.task.value
        #elseif os(iOS)
        // Starkfin for iOS: as on tvOS. A link that brings the app back after the inactivity threshold signs out
        // first, then waits for a sign-in or sign-out still being applied (review S1, S2).
        if starkfinShouldShowWhosWatching() {
            await signOut(reason: .backgroundTimeout)
            Defaults[.backgroundTimeStamp] = .now
        }

        await sessionTransition?.task.value
        #endif

        do {
            #if os(tvOS)
            // Starkfin household profiles: a link for one opens it through `/switch` with its main account's
            // sign-in, asking its PIN if it has one (household profiles spec 8). The profile lock still applies.
            if let householdTile = StarkfinHouseholdStore.tile(forProfileID: deepLink.userID, serverID: deepLink.serverID) {
                let profileLock = StarkfinProfileLockStore.activeLock()
                guard await starkfinAllowsLink(forProfileID: householdTile.profileID, lock: profileLock) else { return }

                // Starkfin: a cold launch by a link for the locked household profile resumes its stored session,
                // as any locked launch does: a relaunch, not an open (plan D2). `start()` steps aside while a
                // link is signing in, so it runs here.
                if state == .initial, let profileLock, HouseholdRules.sameID(profileLock.profileID, householdTile.profileID) {
                    await start()
                }

                let isSameUserSession = currentSession.map { HouseholdRules.sameID($0.user.id, householdTile.profileID) } ?? false
                if !isSameUserSession {
                    guard let server = StoredValues[.Server.servers].first(where: { $0.id == deepLink.serverID }) else {
                        throw DeepLinkError.missingServer(deepLink.serverID)
                    }

                    try await StarkfinHouseholdOpener.open(
                        householdTile,
                        server: server,
                        authenticationAction: authenticationAction,
                        userSessionManager: self
                    )
                }

                pendingDeepLink = deepLink
                return
            }
            #elseif os(iOS)
            // Starkfin for iOS: a household profile's link opens through `/switch`, as on tvOS, and the profile lock
            // still applies (household profiles spec 8; `UserSessionManager+Starkfin.swift`).
            switch try await starkfinOpenHouseholdLink(deepLink, authenticationAction: authenticationAction) {
            case .notHousehold:
                break

            case .opened:
                pendingDeepLink = deepLink
                return

            case .refused:
                return
            }
            #endif

            let deepLinkSession = try session(for: deepLink)

            #if os(tvOS)
            // Starkfin: while a profile is locked, only its own links are followed (NER-935).
            let profileLock = StarkfinProfileLockStore.activeLock()
            guard await starkfinAllowsLink(forProfileID: deepLinkSession.user.id, lock: profileLock) else { return }

            #elseif os(iOS)
            // Starkfin for iOS: while a profile is locked, only its own links are followed (NER-935).
            let profileLock = StarkfinProfileLockStore.activeLock()
            guard await starkfinAllowsLink(forProfileID: deepLinkSession.user.id, lock: profileLock) else { return }

            #endif

            let currentSession = currentSession
            let isSameUserSession = currentSession?.server.id == deepLinkSession.server.id && currentSession?.user.id == deepLinkSession
                .user.id

            if !isSameUserSession {
                #if os(tvOS)
                // Starkfin: the locked profile signs in without its own PIN, as at launch (ruling R4, NER-935).
                if profileLock == nil {
                    try await authenticate(
                        user: deepLinkSession.user,
                        authenticationAction: authenticationAction
                    )
                }
                #else
                // Starkfin for iOS: the locked profile signs in without its own PIN, as at launch (ruling R4, NER-935).
                if profileLock == nil {
                    try await authenticate(
                        user: deepLinkSession.user,
                        authenticationAction: authenticationAction
                    )
                }
                #endif

                try await signIn(userID: deepLinkSession.user.id)
            }

            pendingDeepLink = deepLink
        } catch {
            logger.error(
                "Failed to process deep link",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }

    #if os(tvOS)
    /// Starkfin: while a profile is locked, only its own links are followed. Any other link is dropped before
    /// its PIN or sign-in, with a notice (NER-935). The inactivity sign-out in `handleOpenURL` never runs while
    /// locked (`starkfinShouldShowWhosWatching`), so nobody was signed out for it.
    @MainActor
    private func starkfinAllowsLink(forProfileID profileID: String, lock profileLock: ProfileLock?) async -> Bool {
        guard !ProfileLockRules.allowsPlayLink(forProfileID: profileID, lock: profileLock) else { return true }

        logger.info("Refused a deep link for another profile while a profile is locked")
        StarkfinProfileLockNotice.postRefusedLink(profileLock)

        // Starkfin: a cold launch by the refused link still lands in the locked profile, as any locked launch
        // does. `start()` steps aside while a link is signing in, so it runs here if it hasn't.
        if state == .initial {
            await start()
        }
        return false
    }
    #endif

    @MainActor
    func consumePendingDeepLink() -> DeepLink? {
        defer {
            pendingDeepLink = nil
        }

        return pendingDeepLink
    }

    @MainActor
    func appDidEnterBackground() {
        Defaults[.backgroundTimeStamp] = Date.now
        #if os(tvOS)
        // Starkfin: the next foreground or deep link checks for inactivity (review S1).
        starkfinInactivityCheck.didEnterBackground()
        #elseif os(iOS)
        // Starkfin for iOS: as on tvOS.
        starkfinInactivityCheck.didEnterBackground()
        #endif
    }

    @MainActor
    func appWillEnterForeground() async {
        scheduleServerConnectionResolution()

        Task {
            await refreshServerInformationIfNeeded(reason: .stale)
        }

        #if os(tvOS)
        // Starkfin: Who's Watching after inactivity (spec 5.6) replaces upstream's background sign-out.
        // Checked first, so the check is used up even on Who's Watching (review S1).
        guard starkfinShouldShowWhosWatching(), currentSession != nil else { return }

        await signOut(reason: .backgroundTimeout)
        #else
        // Starkfin for iOS: after the inactivity threshold (4 hours by default, `InactivityPolicy`), Who's Watching,
        // or the profile this device opens straight into (iOS foundation spec 2, NER-956). Never while a profile is
        // locked (`ProfileLockRules.runsReAsk`), and the lock in force is passed on all the same. Checked first, so
        // the check is used up either way.
        guard starkfinShouldShowWhosWatching() else { return }

        let comeBack = StarkfinOpenStraightInto.afterInactivity(
            signedInProfileID: currentSession?.user.id,
            lock: StarkfinProfileLockStore.activeLock()
        )

        switch comeBack {
        case .stay:
            return

        case .whosWatching:
            guard currentSession != nil else { return }

            await signOut(reason: .backgroundTimeout)

        case let .open(launch):
            await signOut(reason: .backgroundTimeout)
            await starkfinOpenStraight(launch)
        }
        #endif
    }

    #if os(iOS)
    /// Starkfin for iOS: opens the profile this device opens straight into, without its PIN (NER-956). It resumes
    /// the profile's stored sign-in, as a launch does; for a household profile that's the sign-in its last
    /// `/switch` gave (plan ruling R3). A sign-in that fails lands on Who's Watching.
    @MainActor
    private func starkfinOpenStraight(_ launch: OpenStraightIntoLaunch) async {
        let userID: String
        switch launch {
        case let .profile(id), let .householdProfile(id, _), let .lockedProfile(id):
            userID = id
        case .whosWatching:
            return
        }

        Defaults[.lastSignedInUserID] = .signedIn(userID: userID)
        do {
            try await updateCurrentSession(with: resolveStoredSession())
            // As when it's picked on Who's Watching: PIN to leave locks it (NER-935).
            StarkfinProfileLockStore.startIfNeeded(signedInUserID: userID)
        } catch {
            logger.error(
                "Couldn't open straight into a profile",
                metadata: ["error": .string(error.localizedDescription)]
            )
            await updateCurrentSession(with: nil)
        }
    }

    #endif
    private enum ServerInformationRefreshReason {

        case explicitSignIn
        case stale
    }

    private func session(for deepLink: DeepLink) throws -> (server: ServerState, user: UserState) {
        guard let server = StoredValues[.Server.servers].first(where: { $0.id == deepLink.serverID }) else {
            throw DeepLinkError.missingServer(deepLink.serverID)
        }
        guard let user = StoredValues[.User.users].first(where: { $0.id == deepLink.userID && $0.serverID == server.id }) else {
            throw DeepLinkError.missingUser(deepLink.userID)
        }

        return (server, user)
    }

    private func authenticate(
        user: UserState,
        authenticationAction: LocalUserAuthenticationAction
    ) async throws {
        #if os(iOS)
        // Starkfin for iOS: Who's Watching's checks, as on tvOS (`UserSessionManager+Starkfin.swift`).
        // The upstream branch in the `#else` below is dead on iOS: kept only so tvOS-compiled lines stay byte-identical.
        try await starkfinAuthenticate(user: user, authenticationAction: authenticationAction)
        #else
        #if os(tvOS)
        // Starkfin household profiles: a household main with this TV's switch off opens without a PIN (owner,
        // 15 Nov).
        if user.starkfinOpensWithoutPin {
            return
        }

        // Starkfin household profiles: a household main account's PIN is checked on the server (owner, 15 Nov).
        // Opening a profile always asks, with no PIN grace (owner, 16 Nov).
        if try await StarkfinPinGrace.alwaysAsking({
            try await StarkfinHouseholdMainPin.confirmIfFollowsServer(user, reason: nil, authenticationAction: authenticationAction)
        }) != nil {
            return
        }
        #endif

        guard user.accessPolicy != .none else { return }

        #if os(tvOS)
        // Starkfin: a profile waiting out the wrong-PIN limit isn't asked at all (NER-797).
        try StarkfinPinLimit.checkNotLockedOut(user)

        // Starkfin: the PIN submits at its stored length. A household main's names the household PIN.
        let evaluatedPolicy = try await authenticationAction(
            policy: user.accessPolicy,
            reason: user.starkfinOpenPinReason,
            pinPrompt: .existing(user)
        )
        #else
        let evaluatedPolicy = try await authenticationAction(
            policy: user.accessPolicy,
            reason: user.accessPolicy.authenticateReason(user: user)
        )
        #endif

        guard let pinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy else { return }

        if let storedPin = keychain.get("\(user.id)-pin") {
            #if os(tvOS)
            // Starkfin: a play link's PIN counts towards the wrong-PIN limit like Who's Watching's (NER-797).
            try StarkfinPinLimit.verify(pinPolicy.pin, storedPin: storedPin, for: user)
            // Starkfin: a leftover PIN that isn't 4 digits says so (NER-1041).
            StarkfinLegacyPin.usedOwnPin(pinPolicy.pin, of: user)
            #else
            guard pinPolicy.pin == storedPin else {
                throw ErrorMessage(L10n.incorrectPinForUser(user.username))
            }

            #endif
        }
        #endif
    }

    @MainActor
    private func refreshServerInformationIfNeeded(reason: ServerInformationRefreshReason) async {
        guard let currentSession else { return }

        switch reason {
        case .explicitSignIn:
            break
        case .stale:
            guard Defaults[.lastServerInformationRefreshDate].isStale(with: .hours(24)) else { return }
        }

        do {
            try await currentSession.server.updateServerInfo()
            try await currentSession.user.updateUserData(server: currentSession.server)

            Defaults[.lastServerInformationRefreshDate] = Date.now
        } catch {
            logger.error(
                "Unable to refresh server and user information",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }

    private func setupObservations() {
        Notifications[.applicationDidEnterBackground]
            .publisher
            .sink { [weak self] in
                Task { @MainActor in
                    self?.appDidEnterBackground()
                }
            }
            .store(in: &cancellables)

        Notifications[.applicationWillEnterForeground]
            .publisher
            .sink { [weak self] in
                Task { @MainActor in
                    await self?.appWillEnterForeground()
                }
            }
            .store(in: &cancellables)

        observeSocketCommands()
    }

    @MainActor
    private func updateCurrentSession(with newSession: UserSession?) async {
        let previous = sessionTransition?.task
        let id = UUID()

        let task = Task {
            await previous?.value
            await applyCurrentSession(newSession)
        }

        sessionTransition = (id, task)
        await task.value

        if sessionTransition?.id == id {
            sessionTransition = nil
        }
    }

    /// Serialize transitions because starting and stopping session services can suspend
    @MainActor
    private func applyCurrentSession(_ newSession: UserSession?) async {
        let previousSession = currentSession

        await stopActivePlayback()
        previousSession?.willStop()
        await newSession?.willStart()

        currentSession = newSession
        Container.shared.currentUserSession.reset()

        #if os(tvOS)
        // Starkfin: the PIN grace in Settings ends when the profile switches or signs out (owner, 16 Nov).
        StarkfinPinGrace.sessionChanged()

        // Starkfin: a link still waiting for its profile's sidebar app (a new-profile step, or a notice left
        // up) is dropped once another profile, or nobody, is signed in, so it can't play as them later.
        if let pendingDeepLink, !PendingDeepLink.belongs(
            linkServerID: pendingDeepLink.serverID,
            linkUserID: pendingDeepLink.userID,
            toServerID: newSession?.server.id,
            userID: newSession?.user.id
        ) {
            self.pendingDeepLink = nil
        }
        #elseif os(iOS)
        // Starkfin for iOS: the PIN grace in Settings ends when the profile switches or signs out (owner, 16 Nov).
        StarkfinPinGrace.sessionChanged()

        // Starkfin for iOS: a link still waiting for its profile (a new-profile step) is dropped once another
        // profile, or nobody, is signed in, so it can't open as them later (as on tvOS).
        if let pendingDeepLink, !PendingDeepLink.belongs(
            linkServerID: pendingDeepLink.serverID,
            linkUserID: pendingDeepLink.userID,
            toServerID: newSession?.server.id,
            userID: newSession?.user.id
        ) {
            self.pendingDeepLink = nil
        }
        #endif

        if newSession == nil {
            state = .signedOut
        } else {
            state = .signedIn
        }

        newSession?.didStart()
    }

    private func resolveStoredSession() throws -> UserSession? {
        guard case let .signedIn(userId) = Defaults[.lastSignedInUserID] else { return nil }
        guard let user = StoredValues[.User.users].first(property: \.id, equalTo: userId),
              let server = StoredValues[.Server.servers].first(property: \.id, equalTo: user.serverID)
        else {
            Defaults[.lastSignedInUserID] = .signedOut
            throw UserSessionError.invalidStoredSession(userID: userId)
        }

        return .init(
            server: server,
            user: user
        )
    }
}
