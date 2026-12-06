//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A profile's wrong PINs in a row. Stored on the TV per profile, so restarting the app doesn't clear it.
public struct PinAttempts: Equatable, Sendable {

    /// Wrong PINs since the last right one.
    public var failures: Int
    /// When the last wrong PIN was entered. `nil` with no failures.
    public var lastFailure: Date?
    /// Seconds since the TV started when the last wrong PIN was entered (`CLOCK_MONOTONIC`, which keeps
    /// counting while the TV sleeps and can't be changed in Settings). `nil` when not recorded.
    public var lastFailureMonotonic: TimeInterval?
    /// Which start of the TV `lastFailureMonotonic` counts from (`kern.bootsessionuuid`). `nil` when not
    /// recorded.
    public var lastFailureBoot: String?
    /// Where the count's reset time is measured from after a restart (`PinLockout.decayed`): the time since
    /// the TV started, and which start. `nil` means from the last wrong PIN (`lastFailureMonotonic`,
    /// `lastFailureBoot`). Kept apart from those, so the wait itself still goes by the miss.
    public var resetFromMonotonic: TimeInterval?
    public var resetFromBoot: String?
    /// Names this run of misses: set by the miss that starts a count from zero, kept by later misses, gone with
    /// the count. It tells a take-back whether the count it's undoing is still the same one (fix round 1, M1).
    /// `nil` with no failures, or for a count stored before runs were kept.
    public var runID: String?
    /// Names the last miss alone: every recorded miss gets its own, so a take-back can tell whether the last miss
    /// counted is the one it's undoing. `nil` with no failures, or for a count stored before misses were named.
    public var lastMissID: String?

    public init(
        failures: Int = 0,
        lastFailure: Date? = nil,
        lastFailureMonotonic: TimeInterval? = nil,
        lastFailureBoot: String? = nil,
        resetFromMonotonic: TimeInterval? = nil,
        resetFromBoot: String? = nil,
        runID: String? = nil,
        lastMissID: String? = nil
    ) {
        self.failures = max(failures, 0)
        self.lastFailure = lastFailure
        self.lastFailureMonotonic = lastFailureMonotonic
        self.lastFailureBoot = lastFailureBoot
        self.resetFromMonotonic = resetFromMonotonic
        self.resetFromBoot = resetFromBoot
        self.runID = runID
        self.lastMissID = lastMissID
    }
}

/// `PinAttempts` as the app stores it: whole seconds, 0 or "" for none. Every read and write goes through this,
/// so the tests see exactly what the app reads back (fix round 1, M6).
public struct StoredPinAttempts: Equatable, Sendable {

    public var failures: Int
    /// Seconds since 1970.
    public var lastFailure: Int
    public var lastFailureMonotonic: Int
    public var lastFailureBoot: String
    public var resetFromMonotonic: Int
    public var resetFromBoot: String
    public var runID: String
    public var lastMissID: String

    public init(
        failures: Int = 0,
        lastFailure: Int = 0,
        lastFailureMonotonic: Int = 0,
        lastFailureBoot: String = "",
        resetFromMonotonic: Int = 0,
        resetFromBoot: String = "",
        runID: String = "",
        lastMissID: String = ""
    ) {
        self.failures = failures
        self.lastFailure = lastFailure
        self.lastFailureMonotonic = lastFailureMonotonic
        self.lastFailureBoot = lastFailureBoot
        self.resetFromMonotonic = resetFromMonotonic
        self.resetFromBoot = resetFromBoot
        self.runID = runID
        self.lastMissID = lastMissID
    }
}

public extension PinAttempts {

    init(stored: StoredPinAttempts) {
        self.init(
            failures: stored.failures,
            lastFailure: stored.lastFailure > 0 ? Date(timeIntervalSince1970: TimeInterval(stored.lastFailure)) : nil,
            lastFailureMonotonic: stored.lastFailureMonotonic > 0 ? TimeInterval(stored.lastFailureMonotonic) : nil,
            lastFailureBoot: stored.lastFailureBoot.isEmpty ? nil : stored.lastFailureBoot,
            resetFromMonotonic: stored.resetFromMonotonic > 0 ? TimeInterval(stored.resetFromMonotonic) : nil,
            resetFromBoot: stored.resetFromBoot.isEmpty ? nil : stored.resetFromBoot,
            runID: stored.runID.isEmpty ? nil : stored.runID,
            lastMissID: stored.lastMissID.isEmpty ? nil : stored.lastMissID
        )
    }

    /// Truncated to whole seconds. Values that can't be stored (not finite, or beyond `Int`) are left out.
    var stored: StoredPinAttempts {
        StoredPinAttempts(
            failures: failures,
            lastFailure: lastFailure.map { Self.wholeSeconds($0.timeIntervalSince1970) } ?? 0,
            lastFailureMonotonic: lastFailureMonotonic.map(Self.wholeSeconds) ?? 0,
            lastFailureBoot: lastFailureBoot ?? "",
            resetFromMonotonic: resetFromMonotonic.map(Self.wholeSeconds) ?? 0,
            resetFromBoot: resetFromBoot ?? "",
            runID: runID ?? "",
            lastMissID: lastMissID ?? ""
        )
    }

    private static func wholeSeconds(_ seconds: TimeInterval) -> Int {
        guard seconds.isFinite, seconds > 0, seconds < TimeInterval(Int.max) else { return 0 }

        return Int(seconds)
    }
}

/// The wrong-PIN limit for a profile's own PIN: Who's Watching and approving a Full profile. Five tries,
/// then a wait that grows with each further miss. A right PIN starts again from zero, and so does the
/// Who's Watching re-ask time passing since the last miss (`decayed`).
///
/// It's a device-wide Settings toggle, "Limit wrong PIN attempts", off by default. While it's off no
/// wrong PIN is counted and nobody waits: the PIN checks use the `isOn:` functions. Changing it clears
/// every profile's count, so turning it off ends any wait and turning it on starts from zero.
public enum PinLockout {

    /// The Settings toggle starts off.
    public static let isOnByDefault = false

    /// Wrong PINs in a row before the first wait.
    public static let freeAttempts = 5

    /// The waits in order: after the 5th wrong PIN, after the 6th, then after every later one.
    public static let waits: [TimeInterval] = [30, 2 * 60, 10 * 60]

    /// The wait after `failures` wrong PINs in a row. `nil` while there are fewer than `freeAttempts`.
    public static func wait(afterFailures failures: Int) -> TimeInterval? {
        guard failures >= freeAttempts else { return nil }

        return waits[min(failures - freeAttempts, waits.count - 1)]
    }

    /// Fixes a stamp that can't be used: a miss without a time, or one after `now` (the clock moved back),
    /// is stamped `now`. So a wait never lasts longer than one wait from the moment it is checked.
    public static func normalized(_ attempts: PinAttempts, now: Date) -> PinAttempts {
        guard attempts.failures > 0 else { return attempts }
        guard let lastFailure = attempts.lastFailure, lastFailure <= now else {
            var attempts = attempts
            attempts.lastFailure = now
            return attempts
        }

        return attempts
    }

    /// Seconds before another PIN may be tried, or `nil` when one may be tried now.
    /// Pass `normalized(_:now:)` attempts; a stamp after `now` counts as no time passed.
    ///
    /// With `monotonic` (seconds since the TV started), the wait only ends once both clocks say it has, so
    /// moving the date forward in Settings doesn't end it (NER-821). After a restart the time since the TV
    /// started says nothing, and only the date and time are left to go by. A restart shows as a different
    /// `boot` from the stamp's, or, without one, as a `monotonic` below the stamp. The boot is needed once
    /// the TV has been up longer than it had been at the miss (NER-867 L2).
    public static func remainingWait(
        _ attempts: PinAttempts,
        now: Date,
        monotonic: TimeInterval? = nil,
        boot: String? = nil
    ) -> TimeInterval? {
        guard let wait = wait(afterFailures: attempts.failures),
              let elapsed = elapsedSinceLastFailure(attempts, now: now, monotonic: monotonic, boot: boot)
        else { return nil }

        let remaining = wait - elapsed

        return remaining > 0 ? remaining : nil
    }

    /// Time since the last wrong PIN, by the same clocks as `remainingWait`. `nil` with no stamp.
    static func elapsedSinceLastFailure(
        _ attempts: PinAttempts,
        now: Date,
        monotonic: TimeInterval?,
        boot: String?
    ) -> TimeInterval? {
        guard let lastFailure = attempts.lastFailure else { return nil }

        var elapsed = max(now.timeIntervalSince(lastFailure), 0)
        let restarted = boot != nil && attempts.lastFailureBoot != nil && boot != attempts.lastFailureBoot
        if !restarted, let monotonic, let stamp = attempts.lastFailureMonotonic, monotonic >= stamp {
            elapsed = min(elapsed, monotonic - stamp)
        }

        return elapsed
    }

    /// The count starts again once `resetAfter` has passed since the last wrong PIN (NER-797, owner
    /// ruling): the app's Who's Watching re-ask time, 4 hours by default. `nil` (the re-ask is off) never
    /// clears it.
    ///
    /// Only the time since the TV started counts, within one start, so neither moving the date forward
    /// nor restarting the TV and then moving it clears the count (security review). After a restart (a
    /// different `boot`, or `monotonic` below the stamp) the count is kept and the reset time is measured
    /// again from this start (`resetFromMonotonic`): at worst it lasts one more reset time. With no
    /// `monotonic` the count is kept.
    public static func decayed(
        _ attempts: PinAttempts,
        monotonic: TimeInterval? = nil,
        boot: String? = nil,
        resetAfter: TimeInterval?
    ) -> PinAttempts {
        guard let resetAfter, attempts.failures > 0, let monotonic else { return attempts }

        let fromMonotonic = attempts.resetFromMonotonic ?? attempts.lastFailureMonotonic
        let fromBoot = attempts.resetFromMonotonic != nil ? attempts.resetFromBoot : attempts.lastFailureBoot
        let restarted = boot != nil && fromBoot != nil && boot != fromBoot

        guard let fromMonotonic, !restarted, monotonic >= fromMonotonic else {
            // A restart, or a miss stamped before the time since start was kept: measure from now.
            var attempts = attempts
            attempts.resetFromMonotonic = monotonic
            attempts.resetFromBoot = boot
            return attempts
        }

        return monotonic - fromMonotonic >= resetAfter ? PinAttempts() : attempts
    }

    /// `attempts` after a wrong PIN at `now`, `monotonic` seconds after the TV's start `boot`. A miss that
    /// starts a count (or one stored without a run) names its run `newRunID`; later misses keep the run. Every
    /// miss gets its own id, `newMissID`.
    public static func recordingFailure(
        _ attempts: PinAttempts,
        now: Date,
        monotonic: TimeInterval? = nil,
        boot: String? = nil,
        newRunID: String = UUID().uuidString,
        newMissID: String = UUID().uuidString
    ) -> PinAttempts {
        let failures = attempts.failures < Int.max ? attempts.failures + 1 : attempts.failures
        let runID = attempts.failures > 0 ? attempts.runID ?? newRunID : newRunID

        return PinAttempts(
            failures: failures,
            lastFailure: now,
            lastFailureMonotonic: monotonic,
            lastFailureBoot: boot,
            runID: runID,
            lastMissID: newMissID
        )
    }

    /// `current` with one miss taken back: the one that turned `before` into `recorded`. For a PIN that was
    /// counted before the server was asked and that the server then couldn't check (owner, 15 Nov).
    ///
    /// The miss is recognised by its own id (`lastMissID`) and its run, never by its time stamps, which storage
    /// rounds to whole seconds, or by the count's position (port of the Samsung Task 9 review fix).
    /// - That miss is still the last one counted: `before`'s stamps with one miss off the current count (exactly
    ///   `before` when nothing else changed), which also cancels any wait it started. A reset time measured
    ///   since (`decayed`) doesn't change that.
    /// - Other misses counted since, in the same run: one is taken off the count and `current`'s stamps are
    ///   kept, so no other miss's wait is shortened.
    /// - Nothing was counted (the limit was off), or the count was cleared, or cleared and counted again: a
    ///   different run, so `current`.
    /// Callers take a miss back once (`StarkfinPinLimit.takeBack` makes it one-shot).
    public static func takingBackFailure(current: PinAttempts, recorded: PinAttempts, before: PinAttempts) -> PinAttempts {
        guard recorded.failures > before.failures,
              current.failures > 0,
              let run = recorded.runID,
              current.runID == run
        else { return current }

        let failures = current.failures - 1
        guard failures > 0 else { return PinAttempts() }

        if let missID = recorded.lastMissID, current.lastMissID == missID {
            var attempts = before
            attempts.failures = failures
            attempts.runID = current.runID
            return attempts
        }

        var attempts = current
        attempts.failures = failures
        return attempts
    }

    // MARK: - The Settings toggle

    /// `remainingWait(_:now:)` while the limit is on. Off, nobody waits, whatever was counted before.
    public static func remainingWait(
        _ attempts: PinAttempts,
        now: Date,
        monotonic: TimeInterval? = nil,
        boot: String? = nil,
        isOn: Bool
    ) -> TimeInterval? {
        guard isOn else { return nil }

        return remainingWait(attempts, now: now, monotonic: monotonic, boot: boot)
    }

    /// `recordingFailure(_:now:)` while the limit is on. Off, a wrong PIN isn't counted: `attempts` is
    /// returned unchanged.
    public static func recordingFailure(
        _ attempts: PinAttempts,
        now: Date,
        monotonic: TimeInterval? = nil,
        boot: String? = nil,
        isOn: Bool
    ) -> PinAttempts {
        guard isOn else { return attempts }

        return recordingFailure(attempts, now: now, monotonic: monotonic, boot: boot)
    }

    // MARK: - Text

    /// "30 seconds", "1 minute", "2 minutes": seconds under a minute, then whole minutes, rounded up.
    public static func waitText(_ seconds: TimeInterval) -> String {
        // Clamped first, so a stray value can't trap in `Int(_:)`.
        let seconds = seconds.isFinite ? max(Int(min(seconds, 86400).rounded(.up)), 1) : 1

        if seconds < 60 {
            return seconds == 1 ? "1 second" : "\(seconds) seconds"
        }

        let minutes = (seconds + 59) / 60
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }

    /// Shown instead of the PIN prompt while `username` waits, and for the wrong PIN that starts a wait.
    public static func lockedOutMessage(username: String, remaining: TimeInterval) -> String {
        "Too many wrong PINs for \(username). Try again in \(waitText(remaining))."
    }
}
