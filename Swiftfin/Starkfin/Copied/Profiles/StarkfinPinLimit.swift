//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinPinLimit.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import Foundation

extension Defaults.Keys {

    /// Settings > Profiles, "Limit wrong PIN attempts" (`PinLockout`). Device-wide: every profile on
    /// this TV, approver PINs included. Change it with `StarkfinPinLimit.setOn(_:)`, which clears the counts.
    static let starkfinLimitWrongPins = Key<Bool>(
        "starkfinLimitWrongPins",
        default: PinLockout.isOnByDefault,
        suite: .appSuite
    )
}

extension StoredValues.Keys.User {

    /// Wrong PINs in a row for this profile (`PinLockout`).
    static func starkfinPinFailures(id: String) -> StoredValues.Key<Int> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinFailures", default: 0)
    }

    /// When the last wrong PIN was entered, in whole seconds since 1970. 0 for none.
    static func starkfinPinLastFailure(id: String) -> StoredValues.Key<Int> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinLastFailure", default: 0)
    }

    /// The same moment in whole seconds since the TV started (`StarkfinPinLimit.monotonicNow`). 0 for none.
    static func starkfinPinLastFailureMonotonic(id: String) -> StoredValues.Key<Int> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinLastFailureMonotonic", default: 0)
    }

    /// Which start of the TV that count is from (`StarkfinPinLimit.bootNow`). Empty for none.
    static func starkfinPinLastFailureBoot(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinLastFailureBoot", default: "")
    }

    /// After a restart, the time since start the count's reset time is measured from (`PinLockout.decayed`).
    /// 0 for "from the last wrong PIN".
    static func starkfinPinResetFromMonotonic(id: String) -> StoredValues.Key<Int> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinResetFromMonotonic", default: 0)
    }

    /// Which start of the TV that is. Empty for none.
    static func starkfinPinResetFromBoot(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinResetFromBoot", default: "")
    }

    /// The count's run (`PinAttempts.runID`), so a miss can be taken back. Empty for none.
    static func starkfinPinRunID(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinRunID", default: "")
    }

    /// The last miss's own id (`PinAttempts.lastMissID`), so a take-back knows it's undoing that miss. Empty for none.
    static func starkfinPinLastMissID(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinLastMissID", default: "")
    }
}

extension UserState {

    /// Read and written only when a PIN is checked, never from a view body.
    var starkfinPinAttempts: PinAttempts {
        get {
            StarkfinPinLimit.attempts(ownerID: id)
        }
        nonmutating set {
            StarkfinPinLimit.setAttempts(newValue, ownerID: id)
        }
    }
}

/// The wrong-PIN limit (`PinLockout`) wherever a profile's own PIN is checked: Who's Watching (sign in
/// and delete) and approving a Full profile. One count per profile, shared by all of them, kept in the
/// profile's stored values so a restart doesn't clear it. A right PIN resets it. Only while the Settings
/// toggle (`Defaults.Keys.starkfinLimitWrongPins`) is on; off, nothing is counted and nobody waits.
enum StarkfinPinLimit {

    /// The Settings toggle. Read only when a PIN is checked.
    static var isOn: Bool {
        Defaults[.starkfinLimitWrongPins]
    }

    /// The profile lock's unlock prompt keeps its own count under this owner (NER-935), with the same waits.
    static let profileLockOwnerID = "starkfin-profile-lock"

    /// Wrong PINs in a row for `id`: a profile's id, or `profileLockOwnerID`.
    /// Read through `StoredPinAttempts`, the same whole-second form the StarkfinKit tests use.
    static func attempts(ownerID id: String) -> PinAttempts {
        PinAttempts(stored: StoredPinAttempts(
            failures: StoredValues[.User.starkfinPinFailures(id: id)],
            lastFailure: StoredValues[.User.starkfinPinLastFailure(id: id)],
            lastFailureMonotonic: StoredValues[.User.starkfinPinLastFailureMonotonic(id: id)],
            lastFailureBoot: StoredValues[.User.starkfinPinLastFailureBoot(id: id)],
            resetFromMonotonic: StoredValues[.User.starkfinPinResetFromMonotonic(id: id)],
            resetFromBoot: StoredValues[.User.starkfinPinResetFromBoot(id: id)],
            runID: StoredValues[.User.starkfinPinRunID(id: id)],
            lastMissID: StoredValues[.User.starkfinPinLastMissID(id: id)]
        ))
    }

    static func setAttempts(_ newValue: PinAttempts, ownerID id: String) {
        // Eight separate writes, one per stored value, not one. That's harmless (NER-797): they run
        // back to back straight after a PIN prompt, and only one prompt is ever on screen, so no other
        // check reads in between. If the app died part-way, the count could be one ahead of its stamp,
        // which only measures the wait from an earlier miss (shorter, never longer), or a count could
        // have no stamp, which `PinLockout.normalized` stamps "now", or the count could clear early. Never a
        // wait longer than one wait.
        // The run is written first: a count without its run can't be taken back, which only keeps a miss.
        let stored = newValue.stored
        StoredValues[.User.starkfinPinRunID(id: id)] = stored.runID
        StoredValues[.User.starkfinPinLastMissID(id: id)] = stored.lastMissID
        StoredValues[.User.starkfinPinFailures(id: id)] = stored.failures
        StoredValues[.User.starkfinPinLastFailure(id: id)] = stored.lastFailure
        StoredValues[.User.starkfinPinLastFailureMonotonic(id: id)] = stored.lastFailureMonotonic
        StoredValues[.User.starkfinPinLastFailureBoot(id: id)] = stored.lastFailureBoot
        StoredValues[.User.starkfinPinResetFromMonotonic(id: id)] = stored.resetFromMonotonic
        StoredValues[.User.starkfinPinResetFromBoot(id: id)] = stored.resetFromBoot
    }

    /// The wait left for `id`. The count starts again once the Who's Watching re-ask time has passed since
    /// the last miss (NER-797), and that is stored while the limit is on. `nil` with no wait or the limit off.
    static func remainingWait(
        ownerID id: String,
        now: Date = .now,
        monotonic: TimeInterval = monotonicNow,
        boot: String? = bootNow
    ) -> TimeInterval? {
        let limitIsOn = isOn
        let stored = attempts(ownerID: id)
        let decayed = PinLockout.decayed(
            PinLockout.normalized(stored, now: now),
            monotonic: monotonic,
            boot: boot,
            resetAfter: Defaults[.starkfinInactivityThreshold].interval
        )

        if limitIsOn, decayed != stored {
            setAttempts(decayed, ownerID: id)
        }

        return PinLockout.remainingWait(decayed, now: now, monotonic: monotonic, boot: boot, isOn: limitIsOn)
    }

    /// Counts one wrong PIN for `id` (nothing while the limit is off). Returns the wait it starts, if any.
    static func recordWrongPin(
        ownerID id: String,
        now: Date = .now,
        monotonic: TimeInterval = monotonicNow,
        boot: String? = bootNow
    ) -> TimeInterval? {
        recordMiss(ownerID: id, now: now, monotonic: monotonic, boot: boot).wait
    }

    /// A wrong PIN counted before the server was asked (N1), which `takeBack(_:)` can undo.
    final class RecordedMiss {

        init(ownerID: String, before: PinAttempts, recorded: PinAttempts, wait: TimeInterval?) {
            self.ownerID = ownerID
            self.before = before
            self.recorded = recorded
            self.wait = wait
        }

        /// Set by `takeBack(_:)`: a miss is taken back once, so a second call can't take off another miss.
        fileprivate var takenBack = false

        let ownerID: String
        /// The count before this miss.
        let before: PinAttempts
        /// The count with it.
        let recorded: PinAttempts
        /// The wait it starts, if any.
        let wait: TimeInterval?
    }

    /// `recordWrongPin(ownerID:)`, keeping what's needed to take the miss back.
    static func recordMiss(
        ownerID id: String,
        now: Date = .now,
        monotonic: TimeInterval = monotonicNow,
        boot: String? = bootNow
    ) -> RecordedMiss {
        // A wrong PIN ends that account's grace in Settings, at any prompt (owner, 16 Nov).
        StarkfinPinGrace.wrongPin(ownerID: id)

        let limitIsOn = isOn
        let stored = attempts(ownerID: id)
        let updated = PinLockout.recordingFailure(stored, now: now, monotonic: monotonic, boot: boot, isOn: limitIsOn)

        if updated != stored {
            setAttempts(updated, ownerID: id)
        }

        return RecordedMiss(
            ownerID: id,
            before: stored,
            // As stored, in whole seconds (fix round 1, C1). The take-back goes by the run, not the stamps.
            recorded: PinAttempts(stored: updated.stored),
            wait: PinLockout.remainingWait(updated, now: now, monotonic: monotonic, boot: boot, isOn: limitIsOn)
        )
    }

    /// Takes `miss` back when the server couldn't check that PIN (owner, 15 Nov): the count is as it was before
    /// it, with any wait it started. Misses counted since stay (`PinLockout.takingBackFailure`).
    static func takeBack(_ miss: RecordedMiss) {
        guard !miss.takenBack else { return }

        miss.takenBack = true

        let current = attempts(ownerID: miss.ownerID)
        let restored = PinLockout.takingBackFailure(current: current, recorded: miss.recorded, before: miss.before)

        if restored != current {
            setAttempts(restored, ownerID: miss.ownerID)
        }
    }

    /// Clears `id`'s count.
    static func reset(ownerID id: String) {
        guard attempts(ownerID: id) != PinAttempts() else { return }

        setAttempts(PinAttempts(), ownerID: id)
    }

    /// Seconds since the TV started. Unlike the date, it can't be changed in Settings, and unlike
    /// `systemUptime` it keeps counting while the TV sleeps, so a wait still ends overnight (NER-821).
    static var monotonicNow: TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
    }

    /// This start of the TV (`kern.bootsessionuuid`), so a restart shows even once `monotonicNow` has
    /// passed a stamp from before it (NER-867 L2). `nil` if it can't be read; the limit then falls back to
    /// spotting a restart by `monotonicNow` going back below the stamp.
    static var bootNow: String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return nil }

        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { return nil }

        let boot = String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        return boot.isEmpty ? nil : boot
    }

    /// Turns the limit on or off from Settings. Either way every profile's count is cleared first, so
    /// turning it off ends any wait and turning it on starts from zero.
    static func setOn(_ isOn: Bool) {
        for user in StoredValues[.User.users] {
            reset(user)
        }
        // Starkfin profile lock: the unlock prompt's own count (NER-935).
        reset(ownerID: profileLockOwnerID)

        Defaults[.starkfinLimitWrongPins] = isOn
    }

    /// Throws the wait message while `user` is waiting out a lockout, so no PIN prompt is shown.
    /// Only a `requirePin` profile is ever locked out, and only while the limit is on.
    static func checkNotLockedOut(
        _ user: UserState,
        now: Date = .now,
        monotonic: TimeInterval = monotonicNow,
        boot: String? = bootNow
    ) throws {
        guard user.accessPolicy == .requirePin else { return }

        if let remaining = remainingWait(ownerID: user.id, now: now, monotonic: monotonic, boot: boot) {
            throw ErrorMessage(PinLockout.lockedOutMessage(username: user.username, remaining: remaining))
        }
    }

    /// Checks `pin` against `storedPin` and counts the result. A wrong PIN throws upstream's message, or
    /// the wait message when this miss starts a wait. A missing PIN on either side is wrong.
    static func verify(
        _ pin: String?,
        storedPin: String?,
        for user: UserState,
        now: Date = .now,
        monotonic: TimeInterval = monotonicNow,
        boot: String? = bootNow
    ) throws {
        // A wait that started while the prompt was open still applies.
        try checkNotLockedOut(user, now: now, monotonic: monotonic, boot: boot)

        guard let pin, let storedPin, pin == storedPin else {
            if let remaining = recordWrongPin(ownerID: user.id, now: now, monotonic: monotonic, boot: boot) {
                throw ErrorMessage(PinLockout.lockedOutMessage(username: user.username, remaining: remaining))
            }

            throw ErrorMessage(L10n.incorrectPinForUser(user.username))
        }

        reset(user)
    }

    /// Asks `user` for their own PIN again before a protected change. Under the same wrong-PIN limit as signing
    /// in. Throws on a wrong PIN, during a wait, or `CancellationError` when the prompt is cancelled.
    ///
    /// - A household profile's PIN is on the server, so it's checked there (`StarkfinHouseholdOwnPin`, final
    ///   review I1). It fails closed when the server can't check it.
    /// - A household main always gives its household PIN, whatever its open switch says, through the one gate
    ///   (`StarkfinHouseholdGate`, fix round 1, C1): a missing one is set first, it's checked on the server, and
    ///   this TV's copy only stands in when the server can't check it. It fails closed with nothing to check.
    /// - Any other profile: its PIN on this TV; a profile without one isn't asked, as in Settings today.
    @MainActor
    static func confirmOwnPin(
        of user: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws {
        if user.starkfinIsHouseholdProfile {
            try await StarkfinHouseholdOwnPin.confirm(user, reason: reason, authenticationAction: authenticationAction)
            return
        }

        if user.starkfinIsHouseholdMain {
            try await StarkfinHouseholdGate.confirm(
                .otherProtectedChange,
                by: user,
                reason: reason,
                authenticationAction: authenticationAction
            )
            return
        }

        try await confirmThisTVPin(of: user, reason: reason, authenticationAction: authenticationAction)
    }

    /// `user`'s PIN on this TV, at its stored length; nothing without one.
    @MainActor
    static func confirmThisTVPin(
        of user: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws {
        guard user.starkfinHasPin else { return }

        _ = try await askThisTVPin(of: user, reason: user.starkfinOwnPinReason(reason), authenticationAction: authenticationAction)
    }

    /// `user`'s PIN on this TV at its stored length, checked here under the wrong-PIN limit, and returned. A
    /// Settings prompt is skipped during the account's grace (`StarkfinPinGrace`, owner 16 Nov), returning the
    /// PIN kept from it, and a correct PIN starts the grace again.
    @MainActor
    static func askThisTVPin(
        of user: UserState,
        reason: String?,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> String? {
        if let kept = StarkfinPinGrace.reuse(for: user) {
            return kept.pin
        }

        // Fails closed: with a PIN to ask for and no way to ask, the change doesn't go ahead.
        guard let authenticationAction else { throw ErrorMessage(L10n.unknownError) }

        try checkNotLockedOut(user)

        let promptKind = StarkfinPinGrace.kind
        let evaluatedPolicy = try await authenticationAction(
            policy: .requirePin,
            reason: reason,
            pinPrompt: .existing(user)
        )
        let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin

        try verify(pin, storedPin: Container.shared.keychainService().get("\(user.id)-pin"), for: user)
        // A leftover PIN that isn't 4 digits says so (NER-1041).
        StarkfinLegacyPin.usedOwnPin(pin, of: user)

        if let pin {
            StarkfinPinGrace.confirmed(.thisTV(pin), for: user, askedAs: promptKind)
        }
        return pin
    }

    /// Who's Watching's check, the same as `SelectUserViewModel` makes: only a `requirePin` profile with a
    /// PIN in the keychain is checked. Run before `SelectUserViewModel.signIn`, so a wrong PIN is counted.
    static func verifyOwnPin(_ pin: String, for user: UserState) throws {
        guard user.accessPolicy == .requirePin,
              let storedPin = Container.shared.keychainService().get("\(user.id)-pin") else { return }

        try verify(pin, storedPin: storedPin, for: user)
    }

    /// Clears the count: a right PIN, or a PIN reset from Settings > Profiles.
    static func reset(_ user: UserState) {
        reset(ownerID: user.id)
    }
}
