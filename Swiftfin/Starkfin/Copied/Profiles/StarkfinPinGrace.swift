//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinPinGrace.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Foundation
import os
import StarkfinKit
import UIKit

/// The PIN grace period in Settings (owner, 16 Nov; `PinGraceRules`): for a minute after an account's PIN is
/// typed correctly at a Settings prompt, further Settings prompts for that account's PIN are skipped.
///
/// - A prompt is a Settings prompt while the Settings tab is showing (`settingsIsOpen`), unless the code
///   around it says it always asks (`alwaysAsking`): opening a profile, the profile lock's unlock and PIN to
///   leave, the sign-in question and a link that opens a profile.
/// - The PIN itself is kept in memory only, for the household PIN Homestead needs with a change, and never
///   stored, logged or shown. It's cleared when the grace runs out or ends. Pages don't keep a copy of their own.
/// - It all ends at once when Settings is left (to another tab, Who's Watching, the player or a page sent over it), the profile
///   changes or signs out, the screensaver starts, the app leaves the foreground, or the TV locks. A wrong PIN
///   ends that account's grace, and so does Homestead refusing a PIN kept from it, which then asks as usual.
enum StarkfinPinGrace {

    private struct State: @unchecked Sendable {
        var ledger = PinGraceLedger<ConfirmedMainPin> { StarkfinPinLimit.monotonicNow }
        var settingsIsOpen = false
        var expiry: Task<Void, Never>?
        var reuseCount = 0
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    /// Set around prompts that always ask, whatever is showing.
    @TaskLocal
    private static var alwaysAsks = false

    /// Runs `body` with every PIN prompt in it asking (`PinPromptKind.alwaysAsk`): it neither skips a prompt nor
    /// starts a grace.
    static func alwaysAsking<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> T
    ) async rethrows -> T {
        try await $alwaysAsks.withValue(true) {
            try await body()
        }
    }

    /// The kind of prompt showing now.
    static var kind: PinPromptKind {
        let settingsIsOpen = state.withLock { $0.settingsIsOpen }
        return settingsIsOpen && !alwaysAsks ? .settings : .alwaysAsk
    }

    // MARK: - Settings showing

    /// The Settings tab was chosen, or left: leaving it ends every grace.
    static func setSettingsOpen(_ isOpen: Bool) {
        let wasOpen = state.withLock { state in
            let wasOpen = state.settingsIsOpen
            state.settingsIsOpen = isOpen
            return wasOpen
        }

        if wasOpen, !isOpen {
            endAll()
        }
    }

    /// Another profile was opened, or nobody is signed in: the new sidebar app starts on Home, and every grace
    /// ends.
    static func sessionChanged() {
        state.withLock { $0.settingsIsOpen = false }
        endAll()
    }

    // MARK: - Prompts

    /// What was confirmed for `user` when its prompt can be skipped now, or `nil` when the prompt shows. Never
    /// during the wrong-PIN wait (`StarkfinPinLimit.remainingWait`, which is read only when something is kept).
    static func reuse(for user: UserState) -> ConfirmedMainPin? {
        let kind = kind
        guard kind == .settings else { return nil }

        let hasGrace = state.withLock { state in
            !state.ledger.needsPrompt(accountID: user.id, kind: kind, waitRunning: false)
        }
        guard hasGrace else { return nil }

        let waitRunning = StarkfinPinLimit.remainingWait(ownerID: user.id) != nil

        return state.withLock { state in
            let kept = state.ledger.reuse(accountID: user.id, kind: kind, waitRunning: waitRunning)
            if kept != nil {
                state.reuseCount += 1
            }
            return kept
        }
    }

    /// The PIN kept for `user`, when its prompt can be skipped now.
    static func reusePin(for user: UserState) -> String? {
        reuse(for: user)?.pin
    }

    /// `user`'s PIN was typed correctly at a prompt of `kind`, read when the prompt showed (`StarkfinPinGrace.kind`)
    /// rather than after a server check that can take seconds (fix round 1, M3): at a Settings prompt, its
    /// grace starts again from now. `.notAsked` (nothing typed) changes nothing.
    static func confirmed(_ confirmed: ConfirmedMainPin, for user: UserState, askedAs kind: PinPromptKind) {
        guard confirmed.pin != nil, PinGraceRules.startsGrace(kind) else { return }

        state.withLock { state in
            state.ledger.recordCorrect(accountID: user.id, kind: kind, secret: confirmed)
        }
        observeLeavingForeground()
        scheduleExpiry()
    }

    /// Whether `user`'s last prompt was skipped, so the PIN in use came from the grace.
    static func wasReused(for user: UserState) -> Bool {
        state.withLock { $0.ledger.wasReused(accountID: user.id) }
    }

    /// Counts skipped prompts, so a caller can tell whether the prompts it just ran were skipped (compare it
    /// before and after) without reading the ledger back later (fix round 1, M1).
    static var reuseCount: Int {
        state.withLock { $0.reuseCount }
    }

    /// A wrong PIN for `ownerID`, at any prompt (`StarkfinPinLimit.recordMiss`): its grace ends.
    static func wrongPin(ownerID: String) {
        end(accountID: ownerID)
    }

    /// Homestead refused `accountID`'s PIN: its grace ends. Whether the prompt then shows and the change runs
    /// again is the caller's, from where its PIN came from (`KeptPinSource`; fix round 1, M1). Not a wrong PIN
    /// for the wrong-PIN limit (owner rule 6).
    static func serverRefused(accountID: String) {
        state.withLock { state in
            _ = state.ledger.serverRefused(accountID: accountID)
        }
    }

    // MARK: - Ending it

    /// `accountID`'s grace ends: a wrong PIN, or its PIN changed or removed.
    static func end(accountID: String) {
        state.withLock { state in
            state.ledger.end(accountID: accountID)
        }
    }

    /// Every grace ends: Settings was left, the profile changed or signed out, the screensaver started, the app
    /// left the foreground, or the TV locked.
    static func endAll() {
        let expiry = state.withLock { state in
            state.ledger.endAll()
            let expiry = state.expiry
            state.expiry = nil
            return expiry
        }
        expiry?.cancel()
    }

    // MARK: - Clearing the PIN on time

    /// Clears what's kept once the earliest grace runs out, so a PIN is never kept longer than a minute.
    private static func scheduleExpiry() {
        let task = Task.detached {
            while !Task.isCancelled {
                let next = state.withLock { state in
                    state.ledger.removeExpired()
                    return state.ledger.nextExpiry
                }
                guard let next else { return }

                let delay = max(next - StarkfinPinLimit.monotonicNow, 0) + 0.5
                try? await Task.sleep(for: .seconds(delay))
            }
        }

        let previous = state.withLock { state in
            let previous = state.expiry
            state.expiry = task
            return previous
        }
        previous?.cancel()
    }

    /// The app leaving the foreground (hidden, the TV menu, another app) ends every grace. Observed from the
    /// first grace on, once.
    private static func observeLeavingForeground() {
        _ = foregroundObservers
    }

    private static let foregroundObservers: Void = {
        let center = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                endAll()
            }
        }
    }()
}

extension ConfirmedMainPin {

    /// The PIN confirmed, `nil` when nothing was asked.
    var pin: String? {
        switch self {
        case let .server(pin), let .thisTV(pin): pin
        case .notAsked: nil
        }
    }
}
