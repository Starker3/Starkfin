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
import UIKit

/// A phone's remote while this TV shows Who's Watching (NER-1032, owner 23 Nov): the TV asks, then plays.
///
/// Who's Watching shows in two ways. Signed out (launch, inactivity) there's no session and no socket, so nothing
/// arrives. From the sidebar's profile tab the TV stays signed in to the last profile, so its socket still takes a
/// phone's commands: that's the screen this guards. The profile tab (`StarkfinProfileView`) attaches its shell's tab
/// coordinator when it first shows, and Who's Watching is showing while that coordinator, for the session the command
/// arrived on, has the profile tab (`TabItem.starkfinProfileID`) selected.
///
/// While it shows (`WhosWatchingRemoteRules`):
/// - a play (PlayNow, Shuffle, Instant Mix, PlayMediaSource, PlayTrailers) waits behind Who's Watching's own checks for
///   the signed-in profile, as picking its tile asks them: the profile lock's unlock prompt, then its own PIN, or the
///   household PIN when "Ask for household PIN to open this account" is on (`StarkfinTVSwitchCoordinator.askOnTV`), or
///   a household profile's PIN on the server (`StarkfinHouseholdOwnPin`). The household record is refreshed first and
///   any PIN prompt already open closes as Back would (the switch coordinator's fix round 1 and ruling C7). The right
///   PIN, or none needed, opens the profile as picking its tile does (its lock back on, Home) and plays the newest
///   play that arrived; Cancel, a wrong-PIN wait or a check that couldn't be made plays nothing;
/// - everything else does nothing, except a phone's profile switch request, which keeps its own checks.
///
/// NER-1035 (Homestead 1.0.5): once a held play needs a PIN, the TV opens a held-play request with Homestead naming the
/// kind of PIN (`HeldPlayTVRules.pinKind`), so the phone can offer it too, and shows its prompt as before. The phone's
/// approval (`starkfin:switch-approved:v1:<id>`, routed here by the switch coordinator) is redeemed, and only after a
/// `204` does the prompt close and the profile open and play. The TV reports `Switched` when the profile opened, from
/// either side's PIN, and `Declined` when the checks ended without it. No held-play route (a `404`, no Homestead): as
/// before.
@MainActor
final class StarkfinWhosWatchingRemote {

    static let shared = StarkfinWhosWatchingRemote()

    /// How long a wrong PIN's message shows before the prompt opens again (as the switch coordinator's ruling C9).
    private static let askAgainDelay: Duration = .milliseconds(1500)

    /// How long before the one retry of a held play's redeem (as the switch coordinator's fix round 1).
    private static let redeemRetryDelay: Duration = .seconds(1)

    /// A play waiting for the checks, with the session it arrived on.
    private struct HeldPlay {
        let userSession: UserSession
        let replay: @MainActor () -> Void
    }

    private weak var tabCoordinator: TabCoordinator?
    private weak var tabSession: UserSession?
    /// Choosing the signed-in profile's tile again (`StarkfinProfileView`): its profile lock back on, then Home.
    private var openProfile: (@MainActor () -> Void)?

    /// The newest play waiting; a newer one replaces it while the prompt is open.
    private var held: HeldPlay?
    private var checks: Task<Void, Never>?
    private var checksRun: UUID?
    /// Set while a play that passed the checks runs, so it isn't held again.
    private var isReplaying = false

    /// The held play's request with Homestead while its PIN is asked (NER-1035): opening, then its id (`nil` without
    /// Homestead 1.0.5).
    private var heldRequest: Task<String?, Never>?
    /// The id once Homestead answered, for an approval.
    private var heldRequestID: String?
    /// The TV's prompt for the held play is up (or about to ask again): an approval can still take it.
    private var isAsking = false
    /// H1 hasn't answered yet.
    private var isOpeningRequest = false
    /// An approval that arrived while H1 was pending, with the opening it waits for (controller ruling b).
    private var waitingApproval: (requestID: String, opening: Task<String?, Never>)?
    /// The phone's approval while it's redeemed.
    private var redeeming: Task<Int?, Never>?
    /// The TV's prompt ended during the redeem and waits for its answer (controller ruling c).
    private var isWaitingOnRedeem = false

    private let logger = Logger.swiftfin()

    private init() {}

    private var userSessionManager: UserSessionManager {
        Container.shared.userSessionManager()
    }

    // MARK: - Who's Watching on screen

    /// The profile tab (`StarkfinProfileView`) hands over `userSession`'s sidebar tabs when it appears, and what choosing
    /// the signed-in profile's tile again does.
    func attach(_ tabCoordinator: TabCoordinator, userSession: UserSession?, open: @escaping @MainActor () -> Void) {
        self.tabCoordinator = tabCoordinator
        tabSession = userSession
        openProfile = open
    }

    /// The sidebar's Who's Watching shows for `userSession`.
    func isShowing(for userSession: UserSession) -> Bool {
        guard !isReplaying, let tabCoordinator, let tabSession, tabSession === userSession else { return false }

        return tabCoordinator.selectedTabID == TabItem.starkfinProfileID
    }

    // MARK: - Commands

    /// A `PlayRequest`'s command. `true`: taken here (held or dropped), so the caller does nothing more.
    func takesPlay(command: String?, userSession: UserSession, replay: @escaping @MainActor () -> Void) -> Bool {
        take(WhosWatchingRemoteRules.playAction(command: command, isWhosWatching: isShowing(for: userSession)), userSession, replay)
    }

    /// A `GeneralCommand`. `true`: taken here (held or dropped).
    func takesGeneral(name: String?, userSession: UserSession, replay: @escaping @MainActor () -> Void) -> Bool {
        take(WhosWatchingRemoteRules.generalAction(name: name, isWhosWatching: isShowing(for: userSession)), userSession, replay)
    }

    /// A `PlaystateRequest`. `true`: dropped.
    func takesPlaystate(userSession: UserSession) -> Bool {
        take(WhosWatchingRemoteRules.playstateAction(isWhosWatching: isShowing(for: userSession)), userSession) {}
    }

    private func take(_ action: WhosWatchingRemoteAction, _ userSession: UserSession, _ replay: @escaping @MainActor () -> Void) -> Bool {
        switch action {
        case .handle:
            return false

        case .ignore:
            logger.info("Ignored a remote command while Who's Watching shows")
            return true

        case .askThenPlay:
            held = HeldPlay(userSession: userSession, replay: replay)

            // Its prompt is already open: the newest play waits behind it.
            if checks == nil {
                // An approval ends a run early (NER-1035), so a run forgets only its own task.
                let run = UUID()
                checksRun = run
                checks = Task { @MainActor [weak self] in
                    await self?.runChecks(for: userSession)
                    if self?.checksRun == run {
                        self?.checks = nil
                    }
                }
            }
            return true
        }
    }

    // MARK: - The checks

    private func runChecks(for userSession: UserSession) async {
        let user = userSession.user

        // As the switch coordinator: a PIN prompt already open closes as Back would (ruling C7), and the household
        // record is refreshed before deciding, as Who's Watching's own refresh would (fix round 1).
        Notifications[.starkfinCloseOpenPinPrompt].post()
        await Task.yield()

        if StarkfinHouseholdStore.record(for: user.id) != nil {
            _ = await StarkfinHouseholdStore.refresh(accountID: user.id)
        } else if let main = user.starkfinHouseholdMain {
            _ = await StarkfinHouseholdStore.refresh(accountID: main.id)
        }

        guard isStillHeld(on: userSession) else { return drop() }

        let authenticationAction = StarkfinTVSwitchCoordinator.shared.authenticationAction
        let decision = WhosWatchingRemoteRules.open(
            asksPin: Self.asksPinOnOpen(user),
            isLocked: StarkfinProfileLockStore.activeLock() != nil,
            canAsk: authenticationAction != nil
        )

        switch decision {
        case .openNow:
            openAndPlay(on: userSession)

        case .refuse:
            logger.warning("A remote play on Who's Watching needed a PIN the TV couldn't ask")
            drop()

        case .ask:
            guard let authenticationAction else { return drop() }

            // NER-1035: the phone may offer this PIN too.
            openHeldRequest(on: userSession, pinKind: HeldPlayTVRules.pinKind(
                isLocked: StarkfinProfileLockStore.activeLock() != nil,
                ownPin: user.starkfinHouseholdOwnPin,
                isServerMain: !user.starkfinOpensWithoutPin && StarkfinHouseholdMainPin.serverMain(of: user) != nil
            ))
            isAsking = true

            while true {
                do {
                    try await StarkfinPinGrace.alwaysAsking {
                        try await Self.askToOpen(user, authenticationAction: authenticationAction)
                    }
                    // The phone's approval closed the prompt: it opens and reports.
                    guard !Task.isCancelled else { return }

                    isAsking = false
                    await endHeldRequest(opened: openAndPlay(on: userSession), on: userSession)
                    return
                } catch {
                    guard !Task.isCancelled else { return }

                    if starkfinIsCancellation(error) {
                        logger.info("A remote play on Who's Watching was cancelled on the TV")
                        return await endWithoutPin(on: userSession)
                    }

                    // The TV's usual message for a wrong PIN, a wait or a PIN that couldn't be checked.
                    Notifications[.starkfinHouseholdNotice].post(error.localizedDescription)

                    let failure = TVSwitchRules.pinFailure(
                        message: error.localizedDescription,
                        wrongPinMessages: [
                            L10n.incorrectPinForUser(user.username),
                            HouseholdCopy.wrongMainPin(main: user.username),
                            L10n.invalidPin,
                            ProfileLockRules.wrongUnlockPinMessage,
                        ]
                    )

                    // The message shows before the prompt covers it.
                    if failure == .wrongPin {
                        try? await Task.sleep(for: Self.askAgainDelay)
                    }
                    guard !Task.isCancelled else { return }
                    guard WhosWatchingRemoteRules.asksAgain(
                        after: failure,
                        isWaitRunning: StarkfinPinLimit.remainingWait(ownerID: user.id) != nil,
                        isStillShowing: isStillHeld(on: userSession)
                    ) else {
                        logger.info("A remote play on Who's Watching ended without the right PIN")
                        return await endWithoutPin(on: userSession)
                    }
                }
            }
        }
    }

    /// A play is still waiting, the TV is still signed in to the profile it arrived for, and Who's Watching shows.
    private func isStillHeld(on userSession: UserSession) -> Bool {
        held?.userSession === userSession && userSessionManager.currentSession === userSession && isShowing(for: userSession)
    }

    private func drop() {
        held = nil
    }

    /// Opens the profile as choosing its tile again does (`StarkfinProfileView`): its profile lock back on, then Home.
    /// Then the newest play runs as it would have. Returns whether the profile opened.
    @discardableResult
    private func openAndPlay(on userSession: UserSession) -> Bool {
        guard let play = held, isStillHeld(on: userSession) else {
            drop()
            return false
        }

        held = nil
        openProfile?()

        isReplaying = true
        defer { isReplaying = false }
        play.replay()
        return true
    }

    // MARK: - The phone's PIN (NER-1035)

    /// Opens the held play's request with Homestead, beside the TV's prompt, which doesn't wait for it.
    private func openHeldRequest(on userSession: UserSession, pinKind: HeldPlayPinKind) {
        heldRequestID = nil
        isOpeningRequest = true

        let opening = Task { @MainActor [weak self] () -> String? in
            do {
                let ticket = try await StarkfinTVSwitchClient(userSession: userSession).openHeldPlay(pinKind: pinKind)
                return TVSwitchMessage.isValidRequestID(ticket.requestID) ? ticket.requestID : nil
            } catch {
                // A `404`: a Homestead before 1.0.5, or none. The TV's prompt carries on as before.
                self?.logger.info(
                    "Homestead didn't open a held play",
                    metadata: ["status": .string(HomesteadClient.status(of: error).map(String.init) ?? "no answer")]
                )
                return nil
            }
        }
        heldRequest = opening

        Task { @MainActor [weak self] in
            let id = await opening.value

            guard let self else { return }

            let isCurrent = heldRequest == opening
            if isCurrent {
                heldRequestID = id
                isOpeningRequest = false
            }
            await takeWaitingApproval(after: opening, openedID: id, isCurrent: isCurrent)
        }
    }

    /// H1 answered (controller ruling b): an approval kept while it was pending is redeemed when it's this held play's,
    /// and otherwise goes on to the switch coordinator. If H1 failed or timed out, the id is never learned: the approval
    /// goes on to the switch coordinator, which finds nothing for it, and the phone waits for the request's expiry.
    private func takeWaitingApproval(after opening: Task<String?, Never>, openedID: String?, isCurrent: Bool) async {
        guard let waiting = waitingApproval, waiting.opening == opening else { return }

        waitingApproval = nil

        switch HeldPlayTVRules.afterOpened(heldApprovalID: waiting.requestID, openedID: openedID, isStillAsking: isCurrent && isAsking) {
        case .none, .drop:
            return
        case let .approve(requestID):
            await approve(requestID: requestID)
        case let .passOn(requestID):
            StarkfinTVSwitchCoordinator.shared.receiveApproval(requestID)
        }
    }

    /// The prompt was cancelled on the TV, or its checks gave up. While the phone's approval is being redeemed, the
    /// redeem's answer decides (controller ruling c; owner decision P1, "the phone's right PIN came first"): a `204`
    /// plays and reports `Switched` (`approve`), a refusal lets the Cancel stand and reports `Declined`.
    private func endWithoutPin(on userSession: UserSession) async {
        if HeldPlayTVRules.tvEnded(isRedeeming: redeeming != nil) == .waitForRedeem, let redeeming {
            isAsking = false
            isWaitingOnRedeem = true

            let status = await redeeming.value
            if HeldPlayTVRules.redeemed(status: status) {
                return
            }
            isWaitingOnRedeem = false
        }

        await endUnopened(on: userSession)
    }

    /// The checks ended without the right PIN: nothing plays.
    private func endUnopened(on userSession: UserSession) async {
        drop()
        await endHeldRequest(opened: false, on: userSession)
    }

    /// Reports how the held play ended (`Switched` or `Declined`) and forgets its request.
    private func endHeldRequest(opened: Bool, on userSession: UserSession) async {
        isAsking = false
        isWaitingOnRedeem = false
        isOpeningRequest = false
        guard let opening = heldRequest else { return }

        heldRequest = nil
        heldRequestID = nil

        guard let requestID = await opening.value else { return }

        await report(HeldPlayTVRules.report(opened: opened), requestID: requestID, from: userSession)
    }

    /// A `starkfin:switch-approved:v1:<id>` from the switch coordinator. `true`: it's the held play's (redeemed now), or
    /// H1 hasn't answered yet and it may be (kept until it does, controller ruling b). `false`: the coordinator's own.
    func takeApproval(_ requestID: String) -> Bool {
        switch HeldPlayTVRules.route(approvalID: requestID, openedID: heldRequestID, isOpening: isOpeningRequest, isAsking: isAsking) {
        case .heldPlay:
            Task { @MainActor in
                await approve(requestID: requestID)
            }
            return true

        case .holdUntilOpened:
            guard let opening = heldRequest else { return false }

            // Only the newest is kept; an older one can't be this held play's as well.
            if let older = waitingApproval, older.requestID != requestID {
                StarkfinTVSwitchCoordinator.shared.receiveApproval(older.requestID)
            }
            waitingApproval = (requestID, opening)
            return true

        case .switchCoordinator:
            return false
        }
    }

    /// The phone's PIN was accepted: redeemed with Homestead (one retry, as the switch's), and only after a `204` the
    /// TV's prompt closes as Back would and the profile opens and plays, as the right PIN on the TV does
    /// (`HeldPlayTVRules.afterRedeem`).
    private func approve(requestID: String) async {
        guard HeldPlayTVRules.route(
            approvalID: requestID,
            openedID: heldRequestID,
            isOpening: isOpeningRequest,
            isAsking: isAsking
        ) == .heldPlay,
              redeeming == nil,
              let opening = heldRequest,
              let userSession = held?.userSession
        else { return }

        let redeem = Task { @MainActor [weak self] () -> Int? in
            await self?.redeem(requestID, opening: opening, from: userSession) ?? nil
        }
        redeeming = redeem
        let status = await redeem.value
        redeeming = nil

        switch HeldPlayTVRules.afterRedeem(
            status: status,
            isStillRequest: heldRequestID == requestID && heldRequest == opening,
            isAsking: isAsking,
            isWaitingOnRedeem: isWaitingOnRedeem
        ) {
        case .play:
            isAsking = false
            isWaitingOnRedeem = false
            // The checks end quietly; cancelling them closes a prompt still open.
            checks?.cancel()
            checks = nil

            let opened = openAndPlay(on: userSession)
            if opened {
                UIDevice.feedback(.success)
            }
            await endHeldRequest(opened: opened, on: userSession)

        case .keepAsking, .ignore:
            return

        case .cancelStands:
            // The checks waiting on the redeem report `Declined`.
            return
        }
    }

    /// `POST remote/switch/{id}/redeem`, once more after a second on a server error or a timeout while the held play
    /// still waits for it. Returns the answer's status, `nil` for none.
    private func redeem(_ requestID: String, opening: Task<String?, Never>, from userSession: UserSession) async -> Int? {
        let client = StarkfinTVSwitchClient(userSession: userSession)

        do {
            return try await client.redeemHeldPlay(requestID: requestID)
        } catch {
            let status = HomesteadClient.status(of: error)
            guard HeldPlayTVRules.retriesRedeem(status: status, isTimeout: (error as? URLError)?.code == .timedOut) else {
                logRedeemRefused(status)
                return status
            }
        }

        try? await Task.sleep(for: Self.redeemRetryDelay)

        guard heldRequestID == requestID, heldRequest == opening, isAsking || isWaitingOnRedeem else { return nil }

        do {
            return try await client.redeemHeldPlay(requestID: requestID)
        } catch {
            let status = HomesteadClient.status(of: error)
            logRedeemRefused(status)
            return status
        }
    }

    private func logRedeemRefused(_ status: Int?) {
        logger.info(
            "A held play's approval Homestead didn't redeem was ignored",
            metadata: ["status": .string(status.map(String.init) ?? "no answer")]
        )
    }

    private func report(_ state: TVSwitchState, requestID: String, from userSession: UserSession) async {
        do {
            try await StarkfinTVSwitchClient(userSession: userSession).report(state, requestID: requestID)
        } catch {
            logger.info(
                "Homestead didn't take the held play's state",
                metadata: [
                    "state": .string(state.rawValue),
                    "status": .string(HomesteadClient.status(of: error).map(String.init) ?? "no answer"),
                ]
            )
        }
    }

    // MARK: - Who's Watching's rules for the profile

    /// Whether picking `user`'s tile asks for a PIN: its lock badge's rule, or for a household profile its PIN on the
    /// server (one that can't be checked now counts as asked, so it fails closed).
    private static func asksPinOnOpen(_ user: UserState) -> Bool {
        if let ownPin = user.starkfinHouseholdOwnPin {
            return HouseholdLockRules.ownPinIsAsked(ownPin)
        }
        return user.starkfinAsksPinOnOpen
    }

    /// The tile's checks. A household profile's PIN is on the server: with a profile lock in force, the unlock prompt
    /// first (as `askOnTV`), then the PIN on the household keyboard, checked with `/verify-pin` under the wrong-PIN
    /// limit. Every other profile: the switch coordinator's restatement of Who's Watching's check.
    private static func askToOpen(_ user: UserState, authenticationAction: LocalUserAuthenticationAction) async throws {
        guard user.starkfinIsHouseholdProfile else {
            try await StarkfinTVSwitchCoordinator.askOnTV(for: user, authenticationAction: authenticationAction)
            return
        }

        if StarkfinProfileLockStore.activeLock() != nil {
            try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)
            StarkfinProfileLockStore.end()
        }

        try await StarkfinHouseholdOwnPin.confirm(
            user,
            reason: HouseholdCopy.pinPrompt(name: user.username),
            authenticationAction: authenticationAction
        )
    }
}
