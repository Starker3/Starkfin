//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileLockPrompt.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import SwiftUI
import UIKit

/// The profile lock's unlock prompt (NER-935): tvOS's own number keyboard, titled "Enter a parent's PIN or the
/// Lock PIN". It takes the Lock PIN or any Full profile's PIN.
///
/// - It checks only what's submitted (Part 2 review C1): the last digit at the longest PIN's length, or Done
///   after 4 digits or more. Nothing unlocks while typing, so delete and Cancel give nothing away.
/// - Every submitted miss counts one wrong PIN, except an entry the server couldn't check, or that Homestead's own
///   limit refused (429, NER-977), when no PIN on this TV it was tried against has its length (owner, 15 Nov). A
///   miss closes the prompt with "That PIN isn't right." (NER-948): tvOS has no error haptic, so clearing the
///   field alone said nothing.
/// - Wrong PINs count towards the wrong-PIN limit, under the prompt's own entry
///   (`StarkfinPinLimit.profileLockOwnerID`).
///
/// It also holds the checks before a lock is turned on (owner, 13 Nov evening): the Lock PIN only, your own
/// PIN, or a new Lock PIN (`ProfileLockRules.turnOnCheck`).
enum StarkfinProfileLockPrompt {

    /// Returns once a right PIN is entered. Throws `CancellationError` on Cancel, or the wait message
    /// during a wait. Fails closed: with no way to ask, or nothing to accept, it throws.
    ///
    /// Household profiles (spec 5): a Full household profile's PIN is checked by Homestead. Its PIN is 4 digits
    /// (owner, 15 Nov), so the prompt submits at 4, or at a leftover longer PIN's length on this TV with Done
    /// for 4. A 4-digit entry that no PIN on this TV matches is sent to `/verify-pin`. Done with fewer than 4
    /// does nothing (P1): `WithLocalUserAuthentication` refuses it with
    /// `L10n.invalidPin`, and the prompt opens again with nothing sent or counted.
    ///
    /// A Full household main account's PIN follows the server (owner, 15 Nov): a 4-digit entry is checked on
    /// Homestead for it first, a match becomes its PIN on this TV, and its PIN on this TV unlocks only when the
    /// server gives no answer.
    ///
    /// With server way outs, their main accounts' lists are refreshed first (Part 2 review I2). If that
    /// leaves no way out, the lock ends (ruling R3) and this returns as unlocked; the same after a refused
    /// server check.
    ///
    /// A lock that has already ended, or has lost its profile or its last way out, ends here first and returns
    /// as unlocked (R3, final review I3): never an error with nothing to unlock.
    @MainActor
    static func verify(authenticationAction: LocalUserAuthenticationAction?) async throws {
        guard StarkfinProfileLockStore.activeLock() != nil else { return }
        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        if !StarkfinHouseholdLock.serverPinWayOuts().isEmpty || !StarkfinHouseholdMainPin.lockMains().isEmpty {
            await StarkfinHouseholdLock.refreshWayOutMains()

            guard StarkfinProfileLockStore.activeLock() != nil else { return }
        }

        try checkNotLockedOut()

        while true {
            // A Full household main's PIN follows the server (owner, 15 Nov): its 4-digit PIN on this TV isn't
            // matched here, but checked on the server, with this TV's copy only when there's no answer.
            let serverMains = StarkfinHouseholdMainPin.lockMains()
            let fallbackPins = StarkfinProfileLockStore.serverFirstFallbackPins(serverMains)
            let candidates = StarkfinProfileLockStore.unlockCandidates(serverFirst: serverMains)
            let hasServerCandidates = !StarkfinHouseholdLock.serverPinWayOuts().isEmpty || !serverMains.isEmpty
            guard let longest = HouseholdLockRules.maxEntryLength(localCandidates: candidates, hasServerCandidates: hasServerCandidates)
            else {
                // Nothing left to take: the lock ends (R3, final review I3).
                guard StarkfinProfileLockStore.activeLock() != nil else { return }

                throw ErrorMessage(L10n.unknownError)
            }

            // Nothing is matched while typing (C1). At the longest length the entry is submitted: a miss that
            // the server can't take is one wrong PIN, and the prompt closes with the wrong-PIN message (NER-948).
            let check = StarkfinPinEntryCheck(maxLength: longest) { digits in
                guard HouseholdLockRules.unlockEntryStep(
                    digits,
                    localCandidates: candidates,
                    hasServerCandidates: hasServerCandidates
                ) == .submit else {
                    return .keepTyping
                }
                guard HouseholdLockRules.unlockSubmission(
                    digits,
                    localCandidates: candidates,
                    hasServerCandidates: hasServerCandidates
                ) == .wrong else {
                    return .accept
                }

                UIDevice.feedback(.error)
                return .fail(recordWrongPin() ?? ErrorMessage(ProfileLockRules.wrongUnlockPinMessage))
            }

            let evaluatedPolicy: EvaluatedLocalUserAccessPolicy
            do {
                evaluatedPolicy = try await authenticationAction(
                    policy: .requirePin,
                    reason: ProfileLockRules.unlockPromptTitle,
                    pinPrompt: .checked(check)
                )
            } catch let error as ErrorMessage where error == ErrorMessage(L10n.invalidPin) {
                // Done with fewer than 4 digits (P1): ask again, with nothing checked or counted.
                continue
            }
            let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin ?? ""

            switch HouseholdLockRules.unlockSubmission(pin, localCandidates: candidates, hasServerCandidates: hasServerCandidates) {
            case .tooShort:
                continue

            case .unlocked:
                StarkfinPinLimit.reset(ownerID: StarkfinPinLimit.profileLockOwnerID)
                // A leftover PIN that isn't 4 digits says so (NER-1041).
                StarkfinLegacyPin.usedToUnlock(pin)
                return

            case .checkServer:
                // No PIN on this TV matched, so it's one wrong PIN unless the server says otherwise. It's
                // counted before the server is asked (fix round 2, N1): counted after, a force-quit during
                // the up-to-15 s wait would try the PINs on this TV without limit. A match resets it. This is
                // the only count for this submit.
                let miss = StarkfinPinLimit.recordMiss(ownerID: StarkfinPinLimit.profileLockOwnerID)

                // Household mains first (a match makes it their PIN on this TV), then Full household profiles.
                // A server that gave no answer isn't asked again.
                var silentServers: Set<String> = []
                let mainCheck = try await StarkfinHouseholdMainPin.checkForLock(pin, mains: serverMains, silentServers: &silentServers)
                let (wayOutCheck, wayOutAnswers): (StarkfinHouseholdLock.ServerCheck, [HouseholdOwnPinCheck]) =
                    if mainCheck.match != nil {
                        (.match, [])
                    } else if StarkfinHouseholdLock.serverPinWayOuts().isEmpty {
                        (.wrong, [])
                    } else {
                        await StarkfinHouseholdLock.verifyOnServer(pin, silentServers: silentServers)
                    }

                // No answer for a main: its PIN on this TV decides, as before (owner, 15 Nov). Only those copies
                // were tried: a main whose server answered (wrong, or 429) wasn't (NER-977).
                let triedFallbackPins = HouseholdLockRules.triedFallbackPins(fallbackPins, answers: mainCheck.answersByMain)

                if wayOutCheck == .match || triedFallbackPins.contains(pin) {
                    StarkfinPinLimit.reset(ownerID: StarkfinPinLimit.profileLockOwnerID)
                    return
                }

                let serverCheck: StarkfinHouseholdLock.ServerCheck = if mainCheck.answers.contains(.tooMany) || wayOutCheck == .tooMany {
                    .tooMany
                } else if !mainCheck.unchecked.isEmpty || wayOutCheck == .unreachable {
                    .unreachable
                } else {
                    .wrong
                }

                // No server checked it (owner, 15 Nov): the count is taken back, with any wait it started, unless
                // a PIN on this TV has this length and so was guessed at too. A wrong PIN or a refusal from any
                // server keeps it (fix round 1, I1). Homestead's own limit (429) didn't check it either, so it's
                // taken back too (NER-977). Of the mains' PINs on this TV, only the ones tried count as guessed at.
                let takesBack = HouseholdLockRules.takesBackUncheckedMiss(
                    pin,
                    localCandidates: candidates + triedFallbackPins,
                    answers: mainCheck.answers + wayOutAnswers
                )
                if takesBack {
                    StarkfinPinLimit.takeBack(miss)
                }

                // A refused check refreshed the household, which may have taken the last way out (R3).
                guard StarkfinProfileLockStore.activeLock() != nil else { return }

                UIDevice.feedback(.error)

                // Homestead's limit, not counted here: its message, never this TV's wait (NER-977).
                if takesBack, serverCheck == .tooMany {
                    throw ErrorMessage(HouseholdCopy.tooManyPins)
                }

                // The wait as it stands after any take-back (fix round 1, M2).
                try checkNotLockedOut()

                switch serverCheck {
                case .tooMany:
                    throw ErrorMessage(HouseholdCopy.tooManyPins)
                case .unreachable:
                    throw ErrorMessage(HouseholdCopy.serverPinUnchecked)
                case .match, .wrong:
                    // Wrong: the wrong-PIN message, as for any wrong PIN (NER-948).
                    throw ErrorMessage(ProfileLockRules.wrongUnlockPinMessage)
                }

            case .wrong:
                // Done with digits that match nothing (ruling R9): one wrong PIN, and the wrong-PIN message
                // (NER-948).
                UIDevice.feedback(.error)
                throw recordWrongPin() ?? ErrorMessage(ProfileLockRules.wrongUnlockPinMessage)
            }
        }
    }

    /// Throws the wait message while the unlock prompt is waiting out the wrong-PIN limit.
    static func checkNotLockedOut() throws {
        if let remaining = StarkfinPinLimit.remainingWait(ownerID: StarkfinPinLimit.profileLockOwnerID) {
            throw ErrorMessage(ProfileLockRules.lockedOutMessage(remaining: remaining))
        }
    }

    /// Counts one wrong PIN. The wait message when it starts a wait.
    private static func recordWrongPin() -> ErrorMessage? {
        guard let remaining = StarkfinPinLimit.recordWrongPin(ownerID: StarkfinPinLimit.profileLockOwnerID) else {
            return nil
        }

        return ErrorMessage(ProfileLockRules.lockedOutMessage(remaining: remaining))
    }

    // MARK: - Turning a lock on (owner, 13 Nov evening)

    /// The check that turning a lock on needs now, for the signed-in profile. A household profile's PIN on the
    /// server counts as its own PIN (final review I1).
    @MainActor
    static func turnOnCheck() -> LockTurnOnCheck {
        ProfileLockRules.turnOnCheck(
            hasLockPin: StarkfinProfileLockStore.hasLockPin,
            ownProfileHasPin: Container.shared.currentUserSession()?.user.starkfinAsksOwnPin ?? false
        )
    }

    /// Runs `request`'s check, then turns the lock on. `.setLockPin` first needs a Lock PIN, so it's handed to
    /// `needsLockPin` (`starkfinSetLockPinFirst`). Cancel does nothing; a wrong PIN or a wait goes to `failed`.
    @MainActor
    static func turnOn(
        _ request: StarkfinLockTurnOnRequest,
        authenticationAction: LocalUserAuthenticationAction?,
        needsLockPin: (StarkfinLockTurnOnRequest) -> Void,
        failed: @escaping @MainActor (Error) -> Void
    ) {
        let check = turnOnCheck()
        guard check != .setLockPin else {
            needsLockPin(request)
            return
        }

        Task { @MainActor in
            do {
                // iOS: "lock this iPhone to …", not this TV (plan ruling R7).
                let reason = ProfileLockRules.turnOnPrompt(check, for: request.target).map(StarkfinDevice.wording)

                if check == .enterLockPin {
                    try await verifyLockPin(reason: reason, authenticationAction: authenticationAction)
                } else {
                    // Fails closed: Settings > Profiles is only reached while signed in.
                    guard let user = Container.shared.currentUserSession()?.user else {
                        throw ErrorMessage(L10n.unknownError)
                    }

                    try await StarkfinPinLimit.confirmOwnPin(
                        of: user,
                        reason: reason ?? "",
                        authenticationAction: authenticationAction
                    )
                }

                request.turnOn()
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                failed(error)
            }
        }
    }

    /// The Lock PIN check: only the Lock PIN, submitting at its stored length. Wrong PINs count under the
    /// unlock prompt's entry (`StarkfinPinLimit.profileLockOwnerID`), since it's the same PIN being guessed.
    /// Throws the wrong-Lock-PIN message, the wait message, or `CancellationError`.
    @MainActor
    static func verifyLockPin(reason: String?, authenticationAction: LocalUserAuthenticationAction?) async throws {
        guard let authenticationAction, let lockPin = StarkfinProfileLockStore.lockPin else {
            throw ErrorMessage(L10n.unknownError)
        }

        try checkNotLockedOut()

        let evaluatedPolicy = try await authenticationAction(
            policy: .requirePin,
            reason: reason,
            pinPrompt: .existing(length: PinLength(storedPin: lockPin))
        )

        // A wait that started while the prompt was open still applies.
        try checkNotLockedOut()

        guard ProfileLockRules.isLockPin((evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin, lockPin: lockPin) else {
            if let wait = recordWrongPin() {
                throw wait
            }

            throw ErrorMessage(ProfileLockRules.wrongLockPinMessage)
        }

        StarkfinPinLimit.reset(ownerID: StarkfinPinLimit.profileLockOwnerID)
        // A leftover Lock PIN that isn't 4 digits says so (NER-1041).
        StarkfinLegacyPin.usedLockPin(lockPin)
    }

    /// Asks for a new 4-digit Lock PIN, twice like a profile PIN (`StarkfinPinPrompt.new`), and stores it.
    @MainActor
    static func setNewLockPin(authenticationAction: LocalUserAuthenticationAction?) async throws {
        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        let evaluatedPolicy = try await authenticationAction(
            policy: .requirePin,
            reason: nil,
            pinPrompt: .new(title: ProfileLockRules.newLockPinPrompt)
        )
        guard let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin else {
            throw ErrorMessage(L10n.unknownError)
        }

        StarkfinProfileLockStore.setLockPin(pin)
    }
}

/// A lock waiting for its check: PIN to leave being turned on, or Lock this TV to… a profile.
struct StarkfinLockTurnOnRequest {

    let target: LockTurnOnTarget
    let turnOn: @MainActor () -> Void
}

private struct StarkfinSetLockPinFirstModifier: ViewModifier {

    /// How long the dialog takes to close, before focus can be put back on the row that opened it.
    private static let dialogDismissDelay: Duration = .milliseconds(350)
    /// After a cancelled new-PIN prompt, focus is put back this often while the keyboard closes, since
    /// tvOS picks its own focus once the keyboard has gone (owner's QA, 14 Nov).
    private static let promptRefocusInterval: Duration = .milliseconds(300)
    private static let promptRefocusTries = 4

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Binding
    var request: StarkfinLockTurnOnRequest?
    @Binding
    var error: Error?

    let onLockPinSet: () -> Void
    /// Puts focus back on the row that asked, when the dialog opened without a remembered focus (Lock this
    /// TV to… is a menu item). `nil` when tvOS remembers it, as for the PIN to leave toggle.
    let restoreFocus: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                ProfileLockRules.setLockPinFirstTitle,
                isPresented: Binding(
                    get: { request != nil },
                    set: { isPresented in
                        if !isPresented {
                            request = nil
                        }
                    }
                ),
                titleVisibility: .visible,
                presenting: request
            ) { request in
                // Straight to the new-PIN prompt, as on the Lock PIN row: always 4 digits (owner, 15 Nov).
                Button(ProfileLockRules.setLockPinFirstButton) {
                    setLockPin(then: request)
                }

                Button(L10n.cancel, role: .cancel) {
                    refocus(tries: 1, every: Self.dialogDismissDelay)
                }
            } message: { _ in
                Text(ProfileLockRules.setLockPinFirstMessage)
            }
    }

    /// The new PIN twice, then the lock turns on. Cancel at any step leaves it off.
    ///
    /// The keyboard gives focus back to whatever had it before the prompt. Here that was this dialog, which
    /// has gone by then, so the row is focused first (as the PIN to leave toggle already is), and again after
    /// a cancelled prompt.
    private func setLockPin(then request: StarkfinLockTurnOnRequest) {
        Task { @MainActor in
            if let restoreFocus {
                restoreFocus()
                try? await Task.sleep(for: Self.dialogDismissDelay)
                restoreFocus()
            }

            do {
                try await StarkfinProfileLockPrompt.setNewLockPin(authenticationAction: authenticationAction)
                UIDevice.feedback(.success)
                onLockPinSet()
                request.turnOn()
            } catch is CancellationError {
                refocus(tries: Self.promptRefocusTries, every: Self.promptRefocusInterval)
            } catch {
                // The error alert gives focus back to the row, which had it before the prompt.
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    /// Focus on the row now, then again `tries` times, `every` apart, while a dialog or keyboard closes.
    private func refocus(tries: Int, every interval: Duration) {
        guard let restoreFocus else { return }

        restoreFocus()

        Task { @MainActor in
            for _ in 0 ..< tries {
                try? await Task.sleep(for: interval)
                restoreFocus()
            }
        }
    }
}

extension View {

    /// The "Set a Lock PIN" step before a lock is turned on, while there's no Lock PIN and the signed-in
    /// profile has no PIN (`LockTurnOnCheck.setLockPin`): a 4-digit PIN, entered twice.
    /// `restoreFocus` puts focus on the row that asked, for a row tvOS doesn't remember (a menu item's).
    func starkfinSetLockPinFirst(
        _ request: Binding<StarkfinLockTurnOnRequest?>,
        error: Binding<Error?>,
        onLockPinSet: @escaping () -> Void = {},
        restoreFocus: (() -> Void)? = nil
    ) -> some View {
        modifier(StarkfinSetLockPinFirstModifier(
            request: request,
            error: error,
            onLockPinSet: onLockPinSet,
            restoreFocus: restoreFocus
        ))
    }
}
