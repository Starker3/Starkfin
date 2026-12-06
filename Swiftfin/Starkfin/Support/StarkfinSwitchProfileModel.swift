//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import Foundation
import Logging
import Observation
import StarkfinKit
import UIKit

/// The switch sheet's work (NER-1026, spec §1):
/// - "Switch Apple TV to main": Homestead's `POST …/switch`, then its status about once a second
///   (`CompanionSwitchFlow`), the household PIN when the TV waits for it, and the refused Play again once the TV
///   is on this phone's profile (plan rulings I4–I6);
/// - "Switch this phone to Kids": this phone's own profile switch, keeping the TV connected (plan ruling I8).
@MainActor
@Observable
final class StarkfinSwitchProfileModel {

    private static let logger = Logger.swiftfin()
    /// After the TV said it switched, how long to wait for the TV list to show it on this profile (plan ruling I6).
    private static let listCatchUpSeconds = 10

    let offer: CompanionSwitchOffer

    /// `nil` while the three choices show.
    private(set) var flow: CompanionSwitchFlow?
    private(set) var isSendingPin = false
    /// Goes up the first time the TV waits for the PIN, so the sheet opens the PIN pad once by itself.
    private(set) var pinPadOpenings = 0

    private let companion: StarkfinCompanionStore
    @ObservationIgnored
    private var work: Task<Void, Never>?

    init(offer: CompanionSwitchOffer, companion: StarkfinCompanionStore) {
        self.offer = offer
        self.companion = companion
    }

    /// The line the sheet shows while switching, also announced to VoiceOver (plan ruling I9).
    var statusText: String? {
        switch flow?.phase {
        case nil:
            nil
        case .sending, .switching, .switched:
            offer.switching
        case .waitingForPin:
            offer.pinNeeded
        case .failed:
            offer.failed
        }
    }

    // MARK: - Switch the TV

    func switchTV() {
        guard flow == nil else { return }

        flow = CompanionSwitchFlow(startedAt: .now)
        work = Task { [weak self] in
            await self?.runTVSwitch()
        }
    }

    /// The sheet went away: stop waiting. The request isn't withdrawn (plan ruling I7).
    func stop() {
        work?.cancel()
        work = nil
    }

    func close() {
        stop()
        companion.sheet = nil
    }

    private func runTVSwitch() async {
        guard let client = companion.householdClient, let phoneUserID = companion.phoneUserID else {
            flow?.requestRefused()
            return
        }

        do {
            let ticket = try await client.requestSwitch(sessionID: offer.sessionID, profileID: phoneUserID)
            flow?.requestAccepted(requestID: ticket.requestID)
        } catch {
            guard !Task.isCancelled else { return }

            Self.logger.info(
                "Homestead didn't take the switch request",
                metadata: ["status": .string(HomesteadClient.status(of: error).map(String.init) ?? "no answer")]
            )
            flow?.requestRefused()
        }

        while !Task.isCancelled, let current = flow, !current.isFinished {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }

            let wasWaiting = flow?.phase == .waitingForPin
            let answer = await answer(client: client)
            flow?.read(answer, now: .now)

            if !wasWaiting, flow?.phase == .waitingForPin {
                pinPadOpenings += 1
            }
        }

        guard !Task.isCancelled, flow?.phase == .switched else { return }

        await playOnceListed()
    }

    private func answer(client: StarkfinHouseholdRemoteClient) async -> CompanionSwitchAnswer {
        if companion.isOnPhoneProfile(deviceID: offer.deviceID) {
            return .tvOnPhoneProfile
        }
        guard let requestID = flow?.requestID else { return .failed }

        do {
            let status = try await client.switchStatus(requestID: requestID)
            return status.state.map(CompanionSwitchAnswer.state) ?? .failed
        } catch {
            return HomesteadClient.status(of: error) == 404 ? .gone : .failed
        }
    }

    /// The TV list shows the TV on this profile (up to 10 s), then the refused Play goes again (plan ruling I6).
    private func playOnceListed() async {
        var waited = 0
        while !companion.isOnPhoneProfile(deviceID: offer.deviceID), waited < Self.listCatchUpSeconds {
            await companion.refresh()
            guard !companion.isOnPhoneProfile(deviceID: offer.deviceID) else { break }

            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }

            waited += 1
        }

        // A Cancel during the catch-up never plays the title.
        guard !Task.isCancelled else { return }

        companion.retry(offer)
        companion.sheet = nil
    }

    /// The household PIN typed on the phone. Never logged.
    func sendPin(_ pin: String) async {
        guard let client = companion.householdClient, let requestID = flow?.requestID, flow?.phase == .waitingForPin else { return }

        isSendingPin = true
        defer { isSendingPin = false }

        let status: Int?
        do {
            try await client.sendSwitchPin(pin, requestID: requestID)
            status = 204
        } catch {
            status = HomesteadClient.status(of: error)
        }

        flow?.pinAnswered(CompanionSwitchRules.pinResult(status: status), mainName: offer.phoneProfileName, tvKind: offer.tvKind)
    }

    // MARK: - Switch this phone

    /// Closes the sheet first: the profile switch replaces the tabs it's on. The root's PIN prompts outlive it.
    func switchPhone(authenticationAction: LocalUserAuthenticationAction?) {
        let offer = offer
        let companion = companion

        close()

        Task { @MainActor in
            await Self.switchPhone(offer, companion: companion, authenticationAction: StarkfinRootPinAction.action ?? authenticationAction)
        }
    }

    private static func switchPhone(
        _ offer: CompanionSwitchOffer,
        companion: StarkfinCompanionStore,
        authenticationAction: LocalUserAuthenticationAction?
    ) async {
        guard let userSession = Container.shared.currentUserSession(),
              let tile = StarkfinHouseholdStore.tile(forProfileID: offer.tvUserID, serverID: userSession.server.id),
              tile.isAvailable
        else {
            companion.post(HouseholdCopy.cannotOpenHere)
            return
        }

        let carried = StarkfinCompanionStore.carryConnection(
            deviceID: offer.deviceID,
            name: offer.tvTitle,
            kind: offer.tvKind,
            toUserID: tile.profileID
        )

        do {
            // As Settings' Switch user: a lock in force asks for a parent's PIN or the Lock PIN first.
            if StarkfinProfileLockStore.activeLock() != nil {
                try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)
                StarkfinProfileLockStore.end()
            }

            try await StarkfinHouseholdOpener.open(
                tile,
                server: userSession.server,
                authenticationAction: authenticationAction,
                userSessionManager: Container.shared.userSessionManager()
            )
            UIDevice.feedback(.success)
        } catch {
            // The switch didn't happen: that profile keeps its own saved TV.
            StarkfinCompanionStore.restoreConnection(carried)

            guard !starkfinIsCancellation(error) else { return }

            logger.error("Couldn't switch this phone to the TV's profile", metadata: ["error": .string(error.localizedDescription)])
            companion.post(error.localizedDescription)
        }
    }
}
