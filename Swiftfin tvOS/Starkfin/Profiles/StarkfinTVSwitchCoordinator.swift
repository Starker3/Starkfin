//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import Foundation
import Logging
import StarkfinKit
import SwiftUI

/// A phone's request to switch this TV to its profile (NER-1026, spec §2). Homestead sends it as Jellyfin's
/// `SendString` (`UserSessionManager+SocketCommands`), and the TV:
/// 1. confirms the request with Homestead (`GET`), and ignores what Homestead doesn't confirm (plan ruling T1);
/// 2. runs its own checks for leaving this profile and opening the target, exactly as the profile tab and Who's
///    Watching ask them, with the root's PIN prompts (`starkfinTVSwitchRequests()`, plan ruling T3);
/// 3. reports `WaitingForPin` before a prompt, `Switched` after the switch, `Declined` when the prompt is cancelled on
///    the TV (plan rulings T5 and T7); a wrong PIN on the TV shows the usual message and asks again, as Who's Watching
///    does, while the request still waits for a PIN and the TV's wrong-PIN limit allows (controller ruling C9);
/// 4. on an approval (the household PIN typed on the phone), redeems it and, only after a `204`, closes its prompt and
///    switches without asking (plan ruling T4). An approval for a play held on Who's Watching goes to
///    `StarkfinWhosWatchingRemote` instead (NER-1035).
@MainActor
final class StarkfinTVSwitchCoordinator {

    static let shared = StarkfinTVSwitchCoordinator()

    /// How long the player gets to close before a PIN prompt opens (plan ruling T6).
    private static let playerCloseDelay: Duration = .milliseconds(800)

    /// How long the TV waits before its one retry of a redeem (fix round 1).
    private static let redeemRetryDelay: Duration = .seconds(1)

    /// How long a wrong PIN's message shows before the prompt opens again (controller ruling C9).
    private static let askAgainDelay: Duration = .milliseconds(1500)

    /// The root's PIN prompts, set by `starkfinTVSwitchRequests()`. `nil` until the root has appeared.
    var authenticationAction: LocalUserAuthenticationAction?

    /// The request this TV is asking a PIN for, or whose PIN the phone may still send.
    private struct Pending {
        let requestID: String
        let target: UserState
        /// The sign-in the request arrived on, for its reports.
        let userSession: UserSession
        var prompt: Task<Void, Never>?
        /// Switched, declined, or taken by an approval: nothing more is done for it.
        var isDone = false
    }

    private var pending: Pending?
    /// The newest switch request that arrived, recorded before anything waits: an older request whose answer comes
    /// back later doesn't replace it (fix round 1).
    private var latestRequestID: String?
    private let logger = Logger.swiftfin()

    private init() {}

    private var userSessionManager: UserSessionManager {
        Container.shared.userSessionManager()
    }

    // MARK: - Messages

    /// A `SendString` command's arguments, from the session it arrived on. Anything that isn't one of Homestead's two
    /// texts is ignored.
    func receive(_ arguments: [String: String]?, userSession: UserSession) {
        guard let message = TVSwitchMessage.parse(arguments: arguments) else {
            logger.debug("Ignored a SendString that isn't a profile switch")
            return
        }

        if case let .switchProfile(requestID) = message {
            latestRequestID = requestID
        }

        Task { @MainActor in
            switch message {
            case let .switchProfile(requestID):
                await start(requestID: requestID, userSession: userSession)
            case let .switchApproved(requestID):
                // The same approval for a play held on Who's Watching goes there, and one that may be its while its
                // request is still being opened waits there (NER-1035); it comes back here if it isn't.
                if !StarkfinWhosWatchingRemote.shared.takeApproval(requestID) {
                    await approve(requestID: requestID)
                }
            }
        }
    }

    // MARK: - A request

    private func start(requestID: String, userSession: UserSession) async {
        let client = StarkfinTVSwitchClient(userSession: userSession)

        let status: TVSwitchStatus
        do {
            status = try await client.status(requestID: requestID)
        } catch {
            logger.info(
                "Ignored a switch request Homestead didn't confirm",
                metadata: ["status": .string(HomesteadClient.status(of: error).map(String.init) ?? "no answer")]
            )
            return
        }

        // Another profile signed in while Homestead answered, so the request was for the one that's gone; or a newer
        // request arrived meanwhile.
        guard isStillCurrent(requestID, on: userSession) else { return }

        var target = storedProfile(status.targetProfileID, on: userSession)

        // A household main's record is refreshed first, so a household PIN added elsewhere is asked for, as
        // Who's Watching and signing out do (fix round 1).
        if let account = target, StarkfinHouseholdStore.record(for: account.id) != nil {
            _ = await StarkfinHouseholdStore.refresh(accountID: account.id)

            guard isStillCurrent(requestID, on: userSession) else { return }

            target = storedProfile(status.targetProfileID, on: userSession)
        }

        let decision = TVSwitchRules.start(status, on: TVSwitchContext(
            deviceID: userSession.client.configuration.deviceID,
            currentUserID: userSession.user.id,
            isTargetStored: target != nil,
            isLocked: StarkfinProfileLockStore.activeLock() != nil,
            targetAsksPin: target.map(Self.asksPin) ?? false,
            canAsk: authenticationAction != nil
        ))

        switch decision {
        case .ignore:
            return

        case .alreadyThere:
            await report(.switched, requestID: requestID, from: userSession)

        case .decline:
            await report(.declined, requestID: requestID, from: userSession)

        case .switchNow:
            guard let target else { return }

            replacePending(with: Pending(requestID: requestID, target: target, userSession: userSession, isDone: true))
            await switchTo(target, requestID: requestID, from: userSession)

        case .askPin:
            guard let target, let authenticationAction else { return }

            replacePending(with: Pending(requestID: requestID, target: target, userSession: userSession))
            await report(.waitingForPin, requestID: requestID, from: userSession)
            await closePlayer()

            // The newer request replaced this one while the player closed.
            guard pending?.requestID == requestID, pending?.isDone == false else { return }

            // A PIN prompt already open on the TV closes as Back would, so this request's prompt can open; it's never
            // declined because another prompt was busy (fix round 1, controller ruling C7).
            Notifications[.starkfinCloseOpenPinPrompt].post()
            await Task.yield()

            guard pending?.requestID == requestID, pending?.isDone == false else { return }

            pending?.prompt = Task { @MainActor [weak self] in
                while true {
                    let outcome: TVSwitchOutcome
                    do {
                        try await Self.askOnTV(for: target, authenticationAction: authenticationAction)
                        outcome = .switched
                    } catch {
                        // Closed by an approval or a newer request: they take it from here.
                        guard !Task.isCancelled else { return }

                        if starkfinIsCancellation(error) {
                            outcome = .cancelledOnTV
                        } else {
                            // The TV's usual message for a wrong PIN, a wait or an unchecked PIN (plan ruling T5).
                            Notifications[.starkfinHouseholdNotice].post(error.localizedDescription)

                            // As Who's Watching: a wrong PIN asks again (controller ruling C9).
                            if await self?.asksAgain(requestID: requestID, target: target, after: error, from: userSession) == true {
                                continue
                            }
                            outcome = .pinFailed
                        }
                    }

                    await self?.promptEnded(requestID: requestID, outcome: outcome)
                    return
                }
            }
        }
    }

    /// Whether `requestID` is still the newest request, and the TV is still on the profile it arrived for.
    private func isStillCurrent(_ requestID: String, on userSession: UserSession) -> Bool {
        latestRequestID == requestID && userSessionManager.currentSession === userSession
    }

    /// The target profile as stored on this TV for the request's server.
    private func storedProfile(_ targetID: String?, on userSession: UserSession) -> UserState? {
        targetID.flatMap { targetID in
            StarkfinProfileStore.users.first { HouseholdRules.sameID($0.id, targetID) && $0.serverID == userSession.server.id }
        }
    }

    private func promptEnded(requestID: String, outcome: TVSwitchOutcome) async {
        guard let current = pending, current.requestID == requestID, !current.isDone else { return }

        pending?.prompt = nil

        switch outcome {
        case .switched:
            pending?.isDone = true
            await switchTo(current.target, requestID: requestID, from: current.userSession)

        case .cancelledOnTV, .couldNotSwitch:
            pending?.isDone = true
            if let state = TVSwitchRules.report(after: outcome) {
                await report(state, requestID: requestID, from: current.userSession)
            }

        case .pinFailed:
            // A wrong-PIN wait, or the request no longer waiting for a PIN: the phone may still send the household
            // PIN until the request expires (plan ruling T5, controller ruling C9).
            break
        }
    }

    /// After a failed PIN on the TV, whether its prompt opens again (controller ruling C9): a wrong PIN, or one the
    /// server couldn't check, while this request is still the TV's, Homestead still waits for a PIN, and no wrong-PIN
    /// wait runs on this TV. Reads the request; reports nothing.
    private func asksAgain(requestID: String, target: UserState, after error: Error, from userSession: UserSession) async -> Bool {
        let failure = TVSwitchRules.pinFailure(
            message: error.localizedDescription,
            wrongPinMessages: [
                L10n.incorrectPinForUser(target.username),
                HouseholdCopy.wrongMainPin(main: target.username),
                L10n.invalidPin,
                ProfileLockRules.wrongUnlockPinMessage,
            ]
        )
        guard failure != .other else { return false }

        // The message shows before the prompt covers it.
        try? await Task.sleep(for: Self.askAgainDelay)

        guard isStillOpen(requestID) else { return false }

        let state = try? await StarkfinTVSwitchClient(userSession: userSession).status(requestID: requestID).state

        guard isStillOpen(requestID) else { return false }

        return TVSwitchRules.asksAgain(
            after: failure,
            state: state,
            isWaitRunning: StarkfinPinLimit.remainingWait(ownerID: target.id) != nil
        )
    }

    /// Whether `requestID` is still this TV's open request, not taken by an approval or a newer request.
    private func isStillOpen(_ requestID: String) -> Bool {
        guard !Task.isCancelled, let current = pending else { return false }

        return current.requestID == requestID && !current.isDone
    }

    // MARK: - An approval

    /// An approval the Who's Watching remote held while its own request was being opened, and that wasn't its
    /// (NER-1035, controller ruling b).
    func receiveApproval(_ requestID: String) {
        Task { @MainActor in
            await approve(requestID: requestID)
        }
    }

    private func approve(requestID: String) async {
        guard let current = pending, current.requestID == requestID, !current.isDone else { return }

        do {
            try await redeem(requestID, from: current.userSession)
        } catch {
            logger.info(
                "An approval Homestead didn't redeem was ignored",
                metadata: ["status": .string(HomesteadClient.status(of: error).map(String.init) ?? "no answer")]
            )
            return
        }

        // The TV's own prompt may have finished while Homestead answered.
        guard let redeemed = pending, redeemed.requestID == requestID, !redeemed.isDone else { return }

        pending?.isDone = true
        pending?.prompt?.cancel()
        pending?.prompt = nil

        // The household PIN is a parent's PIN, which unlocks the TV's profile lock (plan ruling T4). If the switch then
        // fails, the lock goes back on (final review).
        let endedLock = StarkfinProfileLockStore.activeLock()
        if endedLock != nil {
            StarkfinProfileLockStore.end()
        }

        await switchTo(redeemed.target, requestID: requestID, from: redeemed.userSession, restoringOnFailure: endedLock)
    }

    /// Redeems an approval, with one retry after a second on a timeout or a server error while the request is still
    /// open (fix round 1).
    private func redeem(_ requestID: String, from userSession: UserSession) async throws {
        let client = StarkfinTVSwitchClient(userSession: userSession)

        do {
            try await client.redeem(requestID: requestID)
        } catch where Self.isWorthRetrying(error) {
            try await Task.sleep(for: Self.redeemRetryDelay)

            guard let current = pending, current.requestID == requestID, !current.isDone else { throw error }

            try await client.redeem(requestID: requestID)
        }
    }

    private static func isWorthRetrying(_ error: Error) -> Bool {
        if let status = HomesteadClient.status(of: error) {
            return (500 ... 599).contains(status)
        }

        return (error as? URLError)?.code == .timedOut
    }

    // MARK: - Switching

    /// `restoringOnFailure`: the profile lock an approval ended, put back on if the sign-in fails.
    private func switchTo(
        _ target: UserState,
        requestID: String,
        from userSession: UserSession,
        restoringOnFailure endedLock: ProfileLock? = nil
    ) async {
        do {
            if userSessionManager.currentSession?.user.id != target.id {
                try await userSessionManager.signIn(userID: target.id)
            }
            UIDevice.feedback(.success)
        } catch {
            if let endedLock, Defaults[.starkfinProfileLock] == nil {
                Defaults[.starkfinProfileLock] = endedLock
            }
            logger.error("Couldn't switch to the requested profile", metadata: ["error": .string(error.localizedDescription)])
            Notifications[.starkfinHouseholdNotice].post(error.localizedDescription)
            await report(.declined, requestID: requestID, from: userSession)
            return
        }

        // With the new profile's sign-in: the old one may have ended with the switch (plan ruling T7).
        await report(.switched, requestID: requestID, from: userSessionManager.currentSession ?? userSession)
    }

    private func report(_ state: TVSwitchState, requestID: String, from userSession: UserSession) async {
        do {
            try await StarkfinTVSwitchClient(userSession: userSession).report(state, requestID: requestID)
        } catch {
            logger.info(
                "Homestead didn't take the switch's state",
                metadata: [
                    "state": .string(state.rawValue),
                    "status": .string(HomesteadClient.status(of: error).map(String.init) ?? "no answer"),
                ]
            )
        }
    }

    /// A newer request replaces an open one; its prompt closes quietly (plan ruling T8).
    private func replacePending(with new: Pending) {
        pending?.prompt?.cancel()
        pending = new
    }

    /// Leaving a profile closes its player first, as the TV's own menu does, so the prompt isn't left under the
    /// player (plan ruling T6).
    private func closePlayer() async {
        guard userSessionManager.mediaPlayerManager.hasActivePlayback else { return }

        userSessionManager.mediaPlayerManager.stop()
        try? await Task.sleep(for: Self.playerCloseDelay)
    }

    // MARK: - The TV's own checks

    /// Whether opening `user` on Who's Watching asks for a PIN: the rule behind its lock badge.
    private static func asksPin(_ user: UserState) -> Bool {
        HouseholdOpenPinRules.asksPinOnOpen(
            record: StarkfinHouseholdStore.record(for: user.id),
            isAdministrator: user.data.policy?.isAdministrator == true,
            isHouseholdProfile: user.starkfinIsHouseholdProfile,
            hasLocalPin: user.starkfinHasPin,
            switchOn: user.starkfinOpensWithPin
        )
    }

    /// The TV's checks for leaving this profile and opening `target` (plan ruling T3): with a profile lock in force,
    /// the unlock prompt, whose right PIN ends the lock as the profile tab's does; then Who's Watching's check for the
    /// account, restated from `UserSessionManager.authenticate(user:authenticationAction:)`'s tvOS branch (play links
    /// use the same checks as Who's Watching). Throws `CancellationError` on Cancel, or the check's message.
    /// A remote play on Who's Watching asks the same for the signed-in profile (NER-1032).
    static func askOnTV(for target: UserState, authenticationAction: LocalUserAuthenticationAction) async throws {
        if StarkfinProfileLockStore.activeLock() != nil {
            try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)
            StarkfinProfileLockStore.end()
        }

        // A household main with this TV's switch off opens without a PIN.
        if target.starkfinOpensWithoutPin {
            return
        }

        // A household main's PIN is checked on the server. Opening a profile always asks, with no PIN grace.
        if try await StarkfinPinGrace.alwaysAsking({
            try await StarkfinHouseholdMainPin.confirmIfFollowsServer(target, reason: nil, authenticationAction: authenticationAction)
        }) != nil {
            return
        }

        guard target.accessPolicy != .none else { return }

        try StarkfinPinLimit.checkNotLockedOut(target)

        let evaluatedPolicy = try await authenticationAction(
            policy: target.accessPolicy,
            reason: target.starkfinOpenPinReason,
            pinPrompt: .existing(target)
        )
        guard let pinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy else { return }

        if let storedPin = Container.shared.keychainService().get("\(target.id)-pin") {
            try StarkfinPinLimit.verify(pinPolicy.pin, storedPin: storedPin, for: target)
            // A leftover PIN that isn't 4 digits says so (NER-1041).
            StarkfinLegacyPin.usedOwnPin(pinPolicy.pin, of: target)
        }
    }
}

extension Notifications.Key {

    /// A phone's profile switch request is about to ask its PIN on the TV: any PIN prompt already open closes as
    /// Back would (`WithLocalUserAuthentication`; fix round 1, controller ruling C7).
    static var starkfinCloseOpenPinPrompt: Key<Void> {
        Key("starkfinCloseOpenPinPrompt")
    }
}

/// Hands the root's PIN prompts to the switch coordinator.
private struct StarkfinTVSwitchRequestsModifier: ViewModifier {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    func body(content: Content) -> some View {
        content
            .onAppear {
                StarkfinTVSwitchCoordinator.shared.authenticationAction = authenticationAction
            }
    }
}

extension View {

    /// A phone's profile switch requests ask their PINs with this view's prompts (NER-1026). Applied once, at the
    /// signed-in/signed-out root.
    func starkfinTVSwitchRequests() -> some View {
        modifier(StarkfinTVSwitchRequestsModifier())
    }
}
