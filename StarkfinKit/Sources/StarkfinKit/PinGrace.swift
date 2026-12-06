//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// MARK: - The PIN grace period in Settings (owner, 16 Nov)

/// Which kind of PIN prompt is showing.
public enum PinPromptKind: Equatable, Sendable {

    /// A Settings prompt for an account's own PIN, its household PIN, or an approver's PIN. A recent correct PIN
    /// for the same account may skip it.
    case settings
    /// Always asks: opening a profile from Who's Watching, unlocking a locked TV, PIN to leave, the profile
    /// lock's unlock, the sign-in question, and anything outside Settings.
    case alwaysAsk
}

/// The rule (owner, 16 Nov): for 60 seconds from the last PIN typed correctly at a Settings prompt, further
/// Settings prompts for the same account's PIN are skipped. A skipped prompt doesn't extend the 60 seconds;
/// only typing the PIN again restarts them. The wrong-PIN wait means no grace.
public enum PinGraceRules {

    /// One minute (owner, 16 Nov).
    public static let duration: TimeInterval = 60

    /// Whether the prompt shows. `lastCorrectAt` is when this account's PIN was last typed correctly at a
    /// Settings prompt (`nil` for none, or none still in force), and `now` the same clock's time: seconds since
    /// the TV started, which Settings can't change. A clock that has gone back asks.
    public static func needsPrompt(kind: PinPromptKind, lastCorrectAt: TimeInterval?, now: TimeInterval, waitRunning: Bool) -> Bool {
        guard kind == .settings, !waitRunning, let lastCorrectAt else { return true }

        let elapsed = now - lastCorrectAt
        return !(elapsed >= 0 && elapsed < duration)
    }

    /// Whether a correct PIN at this prompt starts (or restarts) the grace: only at a Settings prompt.
    public static func startsGrace(_ kind: PinPromptKind) -> Bool {
        kind == .settings
    }

    /// Whether Homestead refusing a PIN (a 400) asks for it again and tries once more (rule 6): only for a PIN
    /// kept from the grace. Any other refused PIN is the change's error, as before.
    public static func asksAgainAfterRefusal(_ source: KeptPinSource) -> Bool {
        source == .keptFromGrace
    }

    /// Whether Homestead accepting a PIN starts the grace: only for one typed at a Settings prompt that nothing
    /// had checked yet (the household PIN keyboard). A kept PIN doesn't restart the minute.
    public static func startsGraceWhenAccepted(_ source: KeptPinSource) -> Bool {
        source == .askedUnchecked
    }
}

/// Where the PIN sent with a change came from, said by the code that got it rather than read back from the
/// ledger later, when the grace may have run out (fix round 1, M1).
public enum KeptPinSource: Equatable, Sendable {

    /// The prompt was skipped: the PIN kept from the grace.
    case keptFromGrace
    /// Typed and already checked where it was typed (or no PIN, or one just set): any grace started then.
    case asked
    /// Typed at a Settings prompt that only Homestead can check: the grace starts once Homestead accepts it.
    case askedUnchecked
}

/// One account's grace: when its PIN was last typed correctly, and what the app keeps of it (in memory only)
/// for server actions that need the PIN itself.
public struct PinGraceEntry<Secret: Sendable>: Sendable {

    public let accountID: String
    public let confirmedAt: TimeInterval
    public let secret: Secret
    /// The last prompt for this account was skipped, so the PIN in use wasn't just typed. A server refusing it
    /// then shows the prompt as usual (owner rule 6).
    public var wasReused: Bool
}

/// The grace for every account on this TV, with an injected clock (seconds since the TV started). The app keeps
/// one, in memory only, and ends it (`endAll`) when Settings is left, the profile changes, the screensaver
/// starts, the app goes to the background or the TV locks.
public struct PinGraceLedger<Secret: Sendable>: Sendable {

    private let clock: @Sendable () -> TimeInterval
    private var entries: [PinGraceEntry<Secret>] = []

    public init(clock: @escaping @Sendable () -> TimeInterval) {
        self.clock = clock
    }

    /// Nothing is kept.
    public var isEmpty: Bool {
        entries.isEmpty
    }

    /// When the next grace runs out, on the ledger's clock, so what it keeps can be cleared then.
    public var nextExpiry: TimeInterval? {
        entries.map { $0.confirmedAt + PinGraceRules.duration }.min()
    }

    private func index(of accountID: String) -> Int? {
        entries.firstIndex { HouseholdRules.sameID($0.accountID, accountID) }
    }

    /// Whether a prompt for `accountID`'s PIN shows.
    public func needsPrompt(accountID: String, kind: PinPromptKind, waitRunning: Bool) -> Bool {
        PinGraceRules.needsPrompt(
            kind: kind,
            lastCorrectAt: index(of: accountID).map { entries[$0].confirmedAt },
            now: clock(),
            waitRunning: waitRunning
        )
    }

    /// The PIN kept for `accountID` when its prompt is skipped, or `nil` when the prompt shows. A grace that has
    /// run out is forgotten here. Doesn't extend the 60 seconds.
    public mutating func reuse(accountID: String, kind: PinPromptKind, waitRunning: Bool) -> Secret? {
        removeExpired()

        guard !needsPrompt(accountID: accountID, kind: kind, waitRunning: waitRunning), let index = index(of: accountID) else {
            return nil
        }

        entries[index].wasReused = true
        return entries[index].secret
    }

    /// `accountID`'s PIN was typed correctly. At a Settings prompt it starts the grace again from now; at an
    /// always-ask prompt it changes nothing.
    public mutating func recordCorrect(accountID: String, kind: PinPromptKind, secret: Secret) {
        guard PinGraceRules.startsGrace(kind) else { return }

        end(accountID: accountID)
        entries.append(PinGraceEntry(accountID: accountID, confirmedAt: clock(), secret: secret, wasReused: false))
    }

    /// A wrong PIN for `accountID`, at any prompt: its grace ends.
    public mutating func wrongPin(accountID: String) {
        end(accountID: accountID)
    }

    /// Whether the last prompt for `accountID` was skipped (its PIN came from the grace).
    public func wasReused(accountID: String) -> Bool {
        index(of: accountID).map { entries[$0].wasReused } ?? false
    }

    /// The server refused `accountID`'s PIN (a wrong PIN, say, changed on the web): its grace ends. Returns
    /// whether that PIN came from the grace, so the prompt shows as usual and the action runs again. It isn't
    /// a wrong PIN for the wrong-PIN limit.
    public mutating func serverRefused(accountID: String) -> Bool {
        let wasReused = wasReused(accountID: accountID)
        end(accountID: accountID)
        return wasReused
    }

    public mutating func end(accountID: String) {
        entries.removeAll { HouseholdRules.sameID($0.accountID, accountID) }
    }

    /// Settings was left, the profile switched or signed out, the screensaver started, the app went to the
    /// background, or the TV locked.
    public mutating func endAll() {
        entries.removeAll()
    }

    /// Forgets every grace that has run out (or whose clock has gone back).
    public mutating func removeExpired() {
        let now = clock()
        entries.removeAll { entry in
            PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: entry.confirmedAt, now: now, waitRunning: false)
        }
    }
}
