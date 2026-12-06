//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import FactoryKit
import Foundation
import Get
import JellyfinAPI
import KeychainSwift
import Logging
import OrderedCollections
import SwiftUI

// TODO: instead of just signing in duplicate user, send event for alert
//       to override existing user access token?
//       - won't require deleting and re-signing in user for password changes
//       - account for local device auth required
// TODO: ignore NSURLErrorDomain Code=-999 cancelled error on sign in
//       - need to make NSError wrappers anyways

@MainActor
@Stateful
final class UserSignInViewModel: ObservableObject {

    typealias AccessPolicyPair = (policy: LocalUserAccessPolicy, evaluated: any EvaluatedLocalUserAccessPolicy)
    /// Starkfin (Apple TV and iOS): `withPassword` says how this sign-in was made, password or Quick Connect, so a
    /// household main signing in again is asked the right thing (NER-1014). It travels with the sign-in it belongs to.
    typealias UserStateDataPair = (state: (state: UserState, accessToken: String), data: UserDto, withPassword: Bool)

    struct EvaluatedPolicyMap {
        let action: (any EvaluatedLocalUserAccessPolicy) -> any EvaluatedLocalUserAccessPolicy

        func callAsFunction(evaluatedPolicy: any EvaluatedLocalUserAccessPolicy) -> any EvaluatedLocalUserAccessPolicy {
            action(evaluatedPolicy)
        }
    }

    @CasePathable
    enum Action {
        case cancel
        case error
        case getPublicData
        case signIn(username: String, password: String)
        case signInQuickConnect(secret: String)

        case save(
            user: UserStateDataPair,
            authenticationAction: (action: LocalUserAuthenticationAction, accessPolicy: LocalUserAccessPolicy, reason: String?),
            evaluatedPolicyMap: EvaluatedPolicyMap
        )
        case saveExisting(
            user: UserStateDataPair,
            replaceForAccessToken: Bool,
            authenticationAction: (action: LocalUserAuthenticationAction, accessPolicy: LocalUserAccessPolicy, reason: String?),
            evaluatedPolicyMap: EvaluatedPolicyMap
        )

        var transition: Transition {
            switch self {
            case .cancel:
                .to(.initial)
            case .error, .save, .saveExisting:
                .none
            case .getPublicData:
                .background(.gettingPublicData)
            case .signIn, .signInQuickConnect:
                .loop(.signingIn)
            }
        }
    }

    enum BackgroundState {
        case gettingPublicData
    }

    enum Event {
        case connected(UserStateDataPair)
        case existingUser(UserStateDataPair)
        case saved(UserState)
    }

    enum State {
        case initial
        case signingIn
    }

    @Published
    private(set) var isQuickConnectEnabled = false
    @Published
    private(set) var publicUsers: [UserDto] = []
    @Published
    private(set) var serverDisclaimer: String? = nil

    private let logger = Logger.swiftfin()
    private var cancellables = Set<AnyCancellable>()

    let server: ServerState

    init(server: ServerState) {
        self.server = server
    }

    @Function(\Action.Cases.getPublicData)
    private func _getPublicData() async throws {
        async let isQuickConnectEnabled = try retrieveIsQuickConnectEnabled()
        async let publicUsers = try retrievePublicUsers()
        async let serverDisclaimer = try retrieveServerDisclaimer()

        self.isQuickConnectEnabled = try await isQuickConnectEnabled
        self.publicUsers = try await publicUsers
        self.serverDisclaimer = try await serverDisclaimer
    }

    @Function(\Action.Cases.signIn)
    private func _signIn(
        _ username: String,
        _ password: String
    ) async throws {
        let username = username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .objectReplacement)

        let password = password
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .objectReplacement)

        #if os(tvOS)
        // Starkfin: only this request's 401 means a wrong username or password (NER-797), so it's worded
        // here; a 401 from Quick Connect or a proxy keeps its own message.
        let response: AuthenticationResult
        do {
            response = try await server.client.signIn(username: username, password: password)
        } catch {
            throw StarkfinSignInError.plain(error, isPasswordSignIn: true)
        }
        #else
        // Starkfin for iOS: only this request's 401 means a wrong username or password, as on tvOS (NER-797).
        let response: AuthenticationResult
        do {
            response = try await server.client.signIn(username: username, password: password)
        } catch {
            throw StarkfinSignInError.plain(error, isPasswordSignIn: true)
        }
        #endif

        guard let accessToken = response.accessToken,
              let userData = response.user,
              let id = userData.id,
              let username = userData.name
        else {
            logger.critical("Missing user data from network call")
            throw ErrorMessage(L10n.unknownError)
        }

        if let existingUser = existingUser(id: id) {
            events.send(.existingUser(((existingUser, accessToken), userData, true)))
        } else {
            let newUserState = UserState(
                id: id,
                serverID: server.id,
                username: username
            )

            events.send(.connected(((newUserState, accessToken), userData, true)))
        }
    }

    @Function(\Action.Cases.signInQuickConnect)
    private func _signInQuickConnect(
        _ secret: String
    ) async throws {
        let response = try await server.client.signIn(quickConnectSecret: secret)

        guard let accessToken = response.accessToken,
              let userData = response.user,
              let id = userData.id,
              let username = userData.name
        else {
            logger.error("Missing user data from network call")
            throw ErrorMessage(L10n.unknownError)
        }

        if let existingUser = existingUser(id: id) {
            events.send(.existingUser(((existingUser, accessToken), userData, false)))
        } else {
            let newUserState = UserState(
                id: id,
                serverID: server.id,
                username: username
            )

            events.send(.connected(((newUserState, accessToken), userData, false)))
        }
    }

    private func existingUser(id: String) -> UserState? {
        StoredValues[.User.users]
            .first { $0.id == id }
    }

    @Function(\Action.Cases.save)
    private func _save(
        _ user: UserStateDataPair,
        _ authenticationAction: (action: LocalUserAuthenticationAction, accessPolicy: LocalUserAccessPolicy, reason: String?),
        _ evaluatedPolicyMap: EvaluatedPolicyMap
    ) async throws {

        let accessPolicy = authenticationAction.accessPolicy

        let evaluatedPolicy = try await evaluatedPolicyMap(
            evaluatedPolicy: authenticationAction.action(
                policy: accessPolicy,
                reason: authenticationAction.reason
            )
        )

        let userState = user.state.state

        let savedUserState = userState
        var users = StoredValues[.User.users]
        users.removeAll { $0.id == savedUserState.id }
        users.append(savedUserState)
        StoredValues[.User.users] = users

        var servers = StoredValues[.Server.servers]
        if let index = servers.firstIndex(where: { $0.id == savedUserState.serverID }) {
            let existingServer = servers[index]
            let userIDs = existingServer.userIDs.appending(savedUserState.id)

            servers[index] = ServerState(
                urls: existingServer.urls,
                currentURL: existingServer.currentURL,
                name: existingServer.name,
                id: existingServer.id,
                userIDs: userIDs
            )

            StoredValues[.Server.servers] = servers
        }

        savedUserState.accessPolicy = accessPolicy
        savedUserState.accessToken = user.state.accessToken
        savedUserState.data = user.data

        #if os(tvOS)
        // Starkfin household profiles: an account added again starts with no out-of-date PIN; per-account values
        // outlive removing it (fix round 2, N2).
        savedUserState.starkfinPinIsOutdated = false
        // Starkfin household profiles: a new sign-in opens without the household PIN until it's asked, once,
        // whether to require it (owner, 15 Nov). A PIN chosen here opens it, as an ordinary account's own PIN
        // does, until the account turns out to be a household main, when it's dropped (fix round 1, I3).
        savedUserState.starkfinOpenPinSwitch = HouseholdOpenPinRules.atSignIn(pinChosen: accessPolicy == .requirePin)
        savedUserState.starkfinPinChosenAtSignIn = accessPolicy == .requirePin
        #elseif os(iOS)
        // Starkfin for iOS: as on tvOS (household profiles, fix rounds 1 and 2; owner, 15 Nov).
        savedUserState.starkfinPinIsOutdated = false
        savedUserState.starkfinOpenPinSwitch = HouseholdOpenPinRules.atSignIn(pinChosen: accessPolicy == .requirePin)
        savedUserState.starkfinPinChosenAtSignIn = accessPolicy == .requirePin
        #endif

        if let evaluatedPinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy {
            if let pinHint = evaluatedPinPolicy.pinHint {
                savedUserState.pinHint = pinHint
            }

            savedUserState.pin = evaluatedPinPolicy.pin
        }

        events.send(.saved(savedUserState))
    }

    @Function(\Action.Cases.saveExisting)
    private func _saveExisting(
        _ user: UserStateDataPair,
        _ replaceForAccessToken: Bool,
        _ authenticationAction: (action: LocalUserAuthenticationAction, accessPolicy: LocalUserAccessPolicy, reason: String?),
        _ evaluatedPolicyMap: EvaluatedPolicyMap
    ) async throws {

        // Starkfin (Apple TV and iOS): a household main signing in again gives no PIN after its password, and its
        // household PIN, checked on Homestead with the new sign-in, after Quick Connect. Any other account gives its
        // PIN on this device, as before (owner, 26 Nov; NER-1014).
        let pinCheck = SignInAgainRules.pinCheck(
            isHouseholdMain: user.state.state.starkfinIsHouseholdMain,
            withPassword: user.withPassword
        )

        switch pinCheck {
        case .none:
            break

        case .householdServer:
            // Checked with the new sign-in, whether it then replaces the stored one or not ("Sign in" keeps it, as
            // upstream), so never only against the device's old copy (NER-1014).
            try await starkfinConfirmHouseholdPin(
                of: user,
                authenticationAction: authenticationAction.action
            ) {
                try await self.starkfinCheckThisDevicePin(of: user, authenticationAction, evaluatedPolicyMap)
            }

        case .thisDevice:
            try await starkfinCheckThisDevicePin(of: user, authenticationAction, evaluatedPolicyMap)
        }

        if replaceForAccessToken {
            user.state.state.accessToken = user.state.accessToken
        }

        #if os(tvOS)
        // Starkfin household profiles: signing in again clears an out-of-date PIN mark (fix round 2, N2), but only
        // once this device's copy was itself checked: a household main's password or Homestead's check says nothing
        // about that copy (NER-1014).
        if SignInAgainRules.clearsOutdatedPinMark(after: pinCheck) {
            user.state.state.starkfinPinIsOutdated = false
        }
        #elseif os(iOS)
        // Starkfin for iOS: as on tvOS (household profiles fix round 2, N2; NER-1014).
        if SignInAgainRules.clearsOutdatedPinMark(after: pinCheck) {
            user.state.state.starkfinPinIsOutdated = false
        }
        #endif

        events.send(.saved(user.state.state))
    }

    /// Starkfin (Apple TV and iOS): the account's PIN on this device, under the wrong-PIN limit (NER-862), as
    /// upstream's existing-user sign-in asked it.
    private func starkfinCheckThisDevicePin(
        of user: UserStateDataPair,
        _ authenticationAction: (action: LocalUserAuthenticationAction, accessPolicy: LocalUserAccessPolicy, reason: String?),
        _ evaluatedPolicyMap: EvaluatedPolicyMap
    ) async throws {
        // A profile waiting out the wrong-PIN limit isn't asked for its PIN (NER-862).
        try StarkfinPinLimit.checkNotLockedOut(user.state.state)

        let evaluatedPolicy = try await evaluatedPolicyMap(
            evaluatedPolicy: authenticationAction.action(
                policy: authenticationAction.accessPolicy,
                reason: authenticationAction.reason
            )
        )

        if let evaluatedPinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy {
            // The existing profile's PIN counts towards the wrong-PIN limit like Who's Watching's (NER-862).
            try StarkfinPinLimit.verify(evaluatedPinPolicy.pin, storedPin: user.state.state.pin, for: user.state.state)
        }
    }

    /// Starkfin (Apple TV and iOS): a household main back through Quick Connect gives its household PIN, checked on
    /// Homestead with the new sign-in (NER-1014, as NER-1043's approval). The new sign-in stays in memory for the
    /// check: it reaches the Keychain only after the check has passed, so a crash or force-quit at the prompt leaves
    /// the old sign-in in place. An account whose PIN no longer follows the server (as the refresh made with the new
    /// sign-in says) gets `checkThisDevice`.
    private func starkfinConfirmHouseholdPin(
        of user: UserStateDataPair,
        authenticationAction: LocalUserAuthenticationAction,
        checkThisDevice: () async throws -> Void
    ) async throws {
        let account = user.state.state

        guard let confirmed = try await StarkfinHouseholdMainPin.confirmMainPin(
            account,
            reason: nil,
            authenticationAction: authenticationAction,
            accessToken: user.state.accessToken
        ) else {
            try await checkThisDevice()
            return
        }

        let followsServer = StarkfinHouseholdMainPin.serverMain(of: account) != nil
        guard SignInAgainRules.accepts(confirmed, followsServer: followsServer) else {
            throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
        }
    }

    private func retrievePublicUsers() async throws -> [UserDto] {
        let request = Paths.getPublicUsers
        let response = try await server.client.send(request)

        return response.value
    }

    private func retrieveServerDisclaimer() async throws -> String? {
        let request = Paths.getBrandingOptions
        let response = try await server.client.send(request)

        guard let disclaimer = response.value.loginDisclaimer, disclaimer.isNotEmpty else { return nil }

        return disclaimer
    }

    private func retrieveIsQuickConnectEnabled() async throws -> Bool {
        let request = Paths.getQuickConnectEnabled
        let response = try await server.client.send(request)

        let isEnabled = try? JSONDecoder().decode(Bool.self, from: response.value)
        return isEnabled ?? false
    }
}
