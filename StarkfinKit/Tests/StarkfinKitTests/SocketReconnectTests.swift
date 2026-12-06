//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit
import Testing

struct SocketBackoffTests {

    @Test
    func `starts at 2 s and doubles to a 60 s cap`() {
        var backoff = SocketBackoff()
        let delays = (0 ..< 8).map { _ in backoff.next() }

        #expect(delays == [2, 4, 8, 16, 32, 60, 60, 60].map { Duration.seconds($0) })
    }

    @Test
    func `reset goes back to 2 s`() {
        var backoff = SocketBackoff()
        for _ in 0 ..< 5 {
            _ = backoff.next()
        }

        backoff.reset()

        #expect(backoff.next() == .seconds(2))
        #expect(backoff.next() == .seconds(4))
    }

    @Test
    func `a fresh backoff and a reset one are equal`() {
        var backoff = SocketBackoff()
        _ = backoff.next()
        backoff.reset()

        #expect(backoff == SocketBackoff())
    }
}

struct SocketReconnectPolicyTests {

    @Test
    func `a signed-in profile reconnects after a drop without any claims`() {
        let action = SocketReconnectPolicy.action(isExplicitReconnect: false, wasRefused: false, isSignedIn: true, hasClaims: false)

        #expect(action == .reconnectAfterBackoff)
    }

    @Test
    func `claims still reconnect`() {
        let action = SocketReconnectPolicy.action(isExplicitReconnect: false, wasRefused: false, isSignedIn: false, hasClaims: true)

        #expect(action == .reconnectAfterBackoff)
    }

    @Test
    func `a refusal waits for a signal even when signed in`() {
        for hasClaims in [false, true] {
            let action = SocketReconnectPolicy.action(isExplicitReconnect: false, wasRefused: true, isSignedIn: true, hasClaims: hasClaims)

            #expect(action == .waitForSignal)
        }
    }

    @Test
    func `an explicit reconnect goes now, refused or not`() {
        for wasRefused in [false, true] {
            let action = SocketReconnectPolicy.action(isExplicitReconnect: true, wasRefused: wasRefused, isSignedIn: true, hasClaims: false)

            #expect(action == .reconnectNow)
        }
    }

    @Test
    func `nothing to stay connected for waits`() {
        let action = SocketReconnectPolicy.action(isExplicitReconnect: false, wasRefused: false, isSignedIn: false, hasClaims: false)

        #expect(action == .waitForSignal)
    }

    /// Every combination, written out (review N11): explicit, refused, signed in, claims → action.
    typealias Row = (isExplicitReconnect: Bool, wasRefused: Bool, isSignedIn: Bool, hasClaims: Bool, expected: SocketReconnectPolicy.Action)

    static let truthTable: [Row] = [
        (false, false, false, false, .waitForSignal),
        (false, false, false, true, .reconnectAfterBackoff),
        (false, false, true, false, .reconnectAfterBackoff),
        (false, false, true, true, .reconnectAfterBackoff),
        (false, true, false, false, .waitForSignal),
        (false, true, false, true, .waitForSignal),
        (false, true, true, false, .waitForSignal),
        (false, true, true, true, .waitForSignal),
        (true, false, false, false, .reconnectNow),
        (true, false, false, true, .reconnectNow),
        (true, false, true, false, .reconnectNow),
        (true, false, true, true, .reconnectNow),
        (true, true, false, false, .reconnectNow),
        (true, true, false, true, .reconnectNow),
        (true, true, true, false, .reconnectNow),
        (true, true, true, true, .reconnectNow),
    ]

    @Test(arguments: truthTable)
    func `the policy matches its truth table`(row: Row) {
        let action = SocketReconnectPolicy.action(
            isExplicitReconnect: row.isExplicitReconnect,
            wasRefused: row.wasRefused,
            isSignedIn: row.isSignedIn,
            hasClaims: row.hasClaims
        )

        #expect(action == row.expected)
    }

    @Test
    func `the truth table covers every combination once`() {
        let inputs = Set(Self.truthTable.map { "\($0.0)\($0.1)\($0.2)\($0.3)" })

        #expect(Self.truthTable.count == 16)
        #expect(inputs.count == 16)
    }
}

/// Review N2: the SDK treats a missing token as final, like a 401/403.
struct SocketEndTests {

    @Test
    func `refused and missing token are refusals, a drop is not`() {
        #expect(SocketEnd.unauthorized.isRefusal)
        #expect(SocketEnd.missingAccessToken.isRefusal)
        #expect(!SocketEnd.dropped.isRefusal)
    }
}
