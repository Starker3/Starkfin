//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// The PIN grace period in Settings (owner, 16 Nov): one minute from the last correct PIN typed.
struct PinGraceTests {

    /// A clock the test moves by hand, in seconds since the TV started.
    private final class TestClock: @unchecked Sendable {
        var now: TimeInterval = 1000
    }

    private let clock = TestClock()

    private let parent = "parent-id"
    private let other = "other-id"

    private func ledger() -> PinGraceLedger<String> {
        let clock = clock
        return PinGraceLedger { clock.now }
    }

    /// A ledger with `parent`'s PIN typed correctly for a Settings prompt at the clock's current time.
    private func ledgerAfterParentPin() -> PinGraceLedger<String> {
        var ledger = ledger()
        ledger.recordCorrect(accountID: parent, kind: .settings, secret: "1234")
        return ledger
    }

    // MARK: - The pure rule

    @Test
    func `the rule skips at 59 s and asks at 60 s and 61 s`() {
        #expect(!PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: 0, now: 59, waitRunning: false))
        #expect(PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: 0, now: 60, waitRunning: false))
        #expect(PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: 0, now: 61, waitRunning: false))
    }

    @Test
    func `the rule asks with no correct PIN, for an always-ask prompt, and during a wait`() {
        #expect(PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: nil, now: 10, waitRunning: false))
        #expect(PinGraceRules.needsPrompt(kind: .alwaysAsk, lastCorrectAt: 0, now: 1, waitRunning: false))
        #expect(PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: 0, now: 1, waitRunning: true))
    }

    @Test
    func `the rule asks when the clock has gone back`() {
        #expect(PinGraceRules.needsPrompt(kind: .settings, lastCorrectAt: 100, now: 99, waitRunning: false))
    }

    // MARK: - The 60 seconds

    @Test
    func `59 s after the PIN skips the prompt and gives the PIN back`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 59

        #expect(!ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        let answer = ledger.reuse(accountID: parent, kind: .settings, waitRunning: false)
        #expect(answer == "1234")
    }

    @Test
    func `61 s after the PIN asks again and forgets the PIN`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 61

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        let answer = ledger.reuse(accountID: parent, kind: .settings, waitRunning: false)
        #expect(answer == nil)
        #expect(ledger.isEmpty)
    }

    @Test
    func `a skipped prompt doesn't extend the 60 seconds`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 50
        let answer = ledger.reuse(accountID: parent, kind: .settings, waitRunning: false)
        #expect(answer == "1234")

        clock.now += 11

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
    }

    @Test
    func `typing the PIN again restarts the 60 seconds`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 50
        ledger.recordCorrect(accountID: parent, kind: .settings, secret: "1234")

        clock.now += 59
        #expect(!ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))

        clock.now += 2
        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
    }

    @Test
    func `the next expiry is 60 s after the PIN, so the PIN can be cleared then`() {
        var ledger = ledgerAfterParentPin()
        #expect(ledger.nextExpiry == 1060)

        clock.now += 60
        ledger.removeExpired()

        #expect(ledger.isEmpty)
        #expect(ledger.nextExpiry == nil)
    }

    // MARK: - Whose PIN

    @Test
    func `a different account asks`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 5

        #expect(ledger.needsPrompt(accountID: other, kind: .settings, waitRunning: false))
        let otherAnswer = ledger.reuse(accountID: other, kind: .settings, waitRunning: false)
        #expect(otherAnswer == nil)
        // The parent's grace is untouched.
        let answer = ledger.reuse(accountID: parent, kind: .settings, waitRunning: false)
        #expect(answer == "1234")
    }

    @Test
    func `the same account written differently skips`() {
        var ledger = ledger()
        ledger.recordCorrect(accountID: "6E1B-AA", kind: .settings, secret: "1234")

        #expect(!ledger.needsPrompt(accountID: "6e1baa", kind: .settings, waitRunning: false))
    }

    @Test
    func `two accounts each keep their own grace`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 30
        ledger.recordCorrect(accountID: other, kind: .settings, secret: "9876")

        clock.now += 31

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        let answer = ledger.reuse(accountID: other, kind: .settings, waitRunning: false)
        #expect(answer == "9876")
    }

    // MARK: - Always-ask prompts

    @Test
    func `an always-ask prompt asks during the grace`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 1

        #expect(ledger.needsPrompt(accountID: parent, kind: .alwaysAsk, waitRunning: false))
        let answer = ledger.reuse(accountID: parent, kind: .alwaysAsk, waitRunning: false)
        #expect(answer == nil)
        // It doesn't end the grace for Settings.
        #expect(!ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
    }

    @Test
    func `a correct PIN at an always-ask prompt starts no grace`() {
        var ledger = ledger()
        ledger.recordCorrect(accountID: parent, kind: .alwaysAsk, secret: "1234")

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        #expect(ledger.isEmpty)
    }

    // MARK: - Wrong PINs

    @Test
    func `a wrong PIN ends the grace`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 5

        ledger.wrongPin(accountID: parent)

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        #expect(ledger.isEmpty)
    }

    @Test
    func `another account's wrong PIN leaves the grace`() {
        var ledger = ledgerAfterParentPin()

        ledger.wrongPin(accountID: other)

        #expect(!ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
    }

    @Test
    func `the wrong-PIN wait means no grace`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 5

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: true))
        let answer = ledger.reuse(accountID: parent, kind: .settings, waitRunning: true)
        #expect(answer == nil)
    }

    // MARK: - The server refusing a kept PIN

    @Test
    func `a server refusal of a reused PIN ends the grace and says it was reused`() {
        var ledger = ledgerAfterParentPin()
        clock.now += 10
        let reused = ledger.reuse(accountID: parent, kind: .settings, waitRunning: false)
        #expect(reused == "1234")

        let answer = ledger.serverRefused(accountID: parent)
        #expect(answer)
        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        #expect(ledger.isEmpty)
    }

    @Test
    func `a server refusal of a PIN just typed ends the grace but isn't a reuse`() {
        var ledger = ledgerAfterParentPin()

        let answer = ledger.serverRefused(accountID: parent)
        #expect(!answer)
        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
    }

    @Test
    func `typing the PIN after a reuse makes it a typed PIN again`() {
        var ledger = ledgerAfterParentPin()
        _ = ledger.reuse(accountID: parent, kind: .settings, waitRunning: false)
        #expect(ledger.wasReused(accountID: parent))

        ledger.recordCorrect(accountID: parent, kind: .settings, secret: "1234")

        #expect(!ledger.wasReused(accountID: parent))
    }

    @Test
    func `a server refusal with no grace changes nothing`() {
        var ledger = ledger()

        let answer = ledger.serverRefused(accountID: parent)
        #expect(!answer)
        #expect(ledger.isEmpty)
    }

    // MARK: - Ending it

    @Test
    func `ending it forgets every account at once`() {
        var ledger = ledgerAfterParentPin()
        ledger.recordCorrect(accountID: other, kind: .settings, secret: "9876")

        ledger.endAll()

        #expect(ledger.isEmpty)
        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        #expect(ledger.needsPrompt(accountID: other, kind: .settings, waitRunning: false))
    }

    @Test
    func `ending one account leaves the others`() {
        var ledger = ledgerAfterParentPin()
        ledger.recordCorrect(accountID: other, kind: .settings, secret: "9876")

        ledger.end(accountID: parent)

        #expect(ledger.needsPrompt(accountID: parent, kind: .settings, waitRunning: false))
        #expect(!ledger.needsPrompt(accountID: other, kind: .settings, waitRunning: false))
    }

    // MARK: - A page sending the household PIN with each change (fix round 1, I1)

    /// The household profile page asks the ledger before every change instead of holding its own copy: the
    /// kept PIN stands for the minute only, the next change after it asks, and nothing is left in memory once
    /// the expiry has run.
    @Test
    func `a page's household PIN stands for the minute only, then is gone`() {
        var ledger = ledgerAfterParentPin()

        clock.now += 30
        #expect(ledger.reuse(accountID: parent, kind: .settings, waitRunning: false) == "1234")

        clock.now += 30
        #expect(ledger.reuse(accountID: parent, kind: .settings, waitRunning: false) == nil)

        ledger.removeExpired()
        #expect(ledger.isEmpty)
        #expect(ledger.nextExpiry == nil)
    }

    /// The expiry clears what's kept at the 60-second mark, even when no prompt asks again.
    @Test
    func `the expiry clears the kept PIN at 60 seconds without any prompt`() {
        var ledger = ledgerAfterParentPin()
        #expect(ledger.nextExpiry == 1000 + PinGraceRules.duration)

        clock.now += 59
        ledger.removeExpired()
        #expect(!ledger.isEmpty)

        clock.now += 1
        ledger.removeExpired()
        #expect(ledger.isEmpty)
    }

    // MARK: - Where the PIN for a change came from (fix round 1, M1)

    /// Only a PIN kept from the grace is asked for again when Homestead refuses it (rule 6). The caller says
    /// where it came from; it isn't read back from the ledger later, when the grace may have run out.
    @Test
    func `a refused PIN is asked for again only when it came from the grace`() {
        #expect(PinGraceRules.asksAgainAfterRefusal(.keptFromGrace))
        #expect(!PinGraceRules.asksAgainAfterRefusal(.asked))
        #expect(!PinGraceRules.asksAgainAfterRefusal(.askedUnchecked))
    }

    /// A PIN typed on the household PIN keyboard is checked only by Homestead: once Homestead accepts it, the
    /// grace starts. A kept PIN doesn't restart the minute, and one already checked when typed started it then.
    @Test
    func `an accepted PIN starts the grace only when nothing had checked it`() {
        #expect(PinGraceRules.startsGraceWhenAccepted(.askedUnchecked))
        #expect(!PinGraceRules.startsGraceWhenAccepted(.asked))
        #expect(!PinGraceRules.startsGraceWhenAccepted(.keptFromGrace))
    }
}
