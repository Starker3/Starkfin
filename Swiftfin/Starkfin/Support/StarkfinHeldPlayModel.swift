//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import Logging
import Observation
import StarkfinKit

/// The held-play sheet's work (NER-1035, spec §1): Homestead's `GET remote/switch/{id}` (the held-play view) about once a
/// second until the TV plays (`Switched`), gives up (`Declined`) or the request expires (`HeldPlayFlow`), and the PIN
/// typed here (`POST remote/switch/{id}/pin`). Cancel here closes only this sheet: the TV's prompt stays.
@MainActor
@Observable
final class StarkfinHeldPlayModel {

    private static let logger = Logger.swiftfin()

    let prompt: HeldPlayPrompt

    /// The request's minute runs from when Homestead opened it, not from when this sheet opened.
    private(set) var flow: HeldPlayFlow
    private(set) var isSendingPin = false

    private let companion: StarkfinCompanionStore
    @ObservationIgnored
    private var work: Task<Void, Never>?

    init(prompt: HeldPlayPrompt, companion: StarkfinCompanionStore) {
        self.prompt = prompt
        self.companion = companion
        self.flow = HeldPlayFlow(startedAt: HeldPlayFlow.requestStart(expiresAt: prompt.expiresAt, now: .now))
    }

    /// The sheet appeared: follow the request.
    func start() {
        guard work == nil, !flow.isFinished else { return }

        work = Task { [weak self] in
            await self?.follow()
        }
    }

    /// The sheet went away: stop following. Nothing is sent to the TV.
    func stop() {
        work?.cancel()
        work = nil
    }

    func close() {
        stop()
        closeSheet()
    }

    private func closeSheet() {
        if case let .heldPlay(shown) = companion.sheet, shown.id == prompt.id {
            companion.sheet = nil
        }
    }

    private func follow() async {
        guard let client = companion.householdClient else { return }

        while !Task.isCancelled, !flow.isFinished {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }

            let answer: HeldPlayAnswer
            do {
                let status = try await client.heldPlayStatus(requestID: prompt.requestID)
                answer = status.state.map(HeldPlayAnswer.state) ?? .failed
            } catch {
                answer = HomesteadClient.status(of: error) == 404 ? .gone : .failed
            }
            guard !Task.isCancelled else { return }

            flow.read(answer, now: .now)
        }
        guard !Task.isCancelled else { return }

        // "Playing on Apple TV" when the TV's own PIN came first; otherwise the sheet just closes.
        if let notice = flow.closingNotice(tvKind: prompt.tvKind) {
            companion.post(notice)
        }
        closeSheet()
    }

    /// The household PIN or the profile's own PIN typed on the phone. Never logged.
    func sendPin(_ pin: String) async {
        guard prompt.takesPin, flow.phase == .waitingForPin, let client = companion.householdClient else { return }

        isSendingPin = true
        defer { isSendingPin = false }

        let status: Int?
        do {
            try await client.sendSwitchPin(pin, requestID: prompt.requestID)
            status = 204
        } catch {
            status = HomesteadClient.status(of: error)
            Self.logger.info(
                "Homestead didn't take the held play's PIN",
                metadata: ["status": .string(status.map(String.init) ?? "no answer")]
            )
        }

        // A profile's wrong PIN in the app's usual words for that profile.
        let profileWording = prompt.profileName.map { L10n.incorrectPinForUser($0) } ?? L10n.invalidPin

        flow.pinAnswered(
            CompanionSwitchRules.pinResult(status: status),
            wrongPin: prompt.wrongPin(profileWording: profileWording),
            tvKind: prompt.tvKind
        )
    }
}
