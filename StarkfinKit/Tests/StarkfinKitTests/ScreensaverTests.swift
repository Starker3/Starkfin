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

struct ScreensaverTests {

    private func sequence(_ values: [Double]) -> @Sendable () -> Double {
        let box = Box(values)
        return { box.next() }
    }

    private final class Box: @unchecked Sendable {
        private let values: [Double]
        private var i = 0
        init(_ values: [Double]) {
            self.values = values
        }

        func next() -> Double {
            defer { i += 1 }
            return values[i % values.count]
        }
    }

    @Test
    func `shuffle rounds and boundary`() {
        let ids = ["a", "b", "c", "d"]
        var s = ScreensaverShuffle(ids: ids, avoidFirst: "a", random: sequence([0.9, 0.1, 0.5, 0.3, 0.7, 0.2]))
        let round1 = (0 ..< 4).compactMap { _ in s.next() }
        #expect(round1.sorted() == ids)
        #expect(round1[0] != "a")
        let round2 = (0 ..< 4).compactMap { _ in s.next() }
        #expect(round2.sorted() == ids)
        #expect(round2[0] != round1[3])
    }

    @Test
    func `shuffle edge cases`() {
        var one = ScreensaverShuffle(ids: ["x"], random: { 0.5 })
        #expect(one.next() == "x")
        #expect(one.next() == "x")
        var none = ScreensaverShuffle(ids: [], random: { 0.5 })
        #expect(none.next() == nil)
    }

    @Test
    func `placement per mode`() {
        typealias R = ScreensaverRules
        #expect(R.placement(for: .landscapes, photoClock: .topLeft) == ScreensaverPlacement(clock: .corner(.topLeft), caption: .bottomLeft))
        #expect(R.placement(for: .landscapes, photoClock: .topLeft, photoCaption: .bottomRight)
            == ScreensaverPlacement(clock: .corner(.topLeft), caption: .bottomRight))
        #expect(R.placement(for: .landscapes) == ScreensaverPlacement(clock: .corner(.topRight), caption: .bottomRight))
        #expect(R.placement(for: .library) == ScreensaverPlacement(clock: .corner(.topRight), caption: .bottomLeft))
        #expect(R.placement(for: .continueWatching) == ScreensaverPlacement(clock: .corner(.topRight), caption: .bottomLeft))
        #expect(R.placement(for: .logo) == ScreensaverPlacement(clock: .corner(.topLeft), caption: nil))
        #expect(R.placement(for: .clock) == ScreensaverPlacement(clock: .random, caption: nil))
    }

    @Test
    func `burn in offset is small deterministic and changes`() {
        for m in 0 ..< 200 {
            let o = ScreensaverRules.burnInOffset(minute: m)
            #expect(abs(o.x) <= 6 && abs(o.y) <= 6)
            #expect(ScreensaverRules.burnInOffset(minute: m) == o)
            let n = ScreensaverRules.burnInOffset(minute: m + 1)
            #expect(n.x != o.x || n.y != o.y)
        }
    }

    @Test
    func `fallback chains`() {
        typealias R = ScreensaverRules
        #expect(R.fallbackChain(.landscapes, signedIn: true) == [.landscapes, .library, .clock])
        #expect(R.fallbackChain(.landscapes, signedIn: false) == [.landscapes, .clock])
        #expect(R.fallbackChain(.continueWatching, signedIn: true) == [.continueWatching, .library, .landscapes, .clock])
        #expect(R.fallbackChain(.continueWatching, signedIn: false) == [.landscapes, .clock])
        #expect(R.fallbackChain(.library, signedIn: true) == [.library, .landscapes, .clock])
        #expect(R.fallbackChain(.library, signedIn: false) == [.landscapes, .clock])
        #expect(R.fallbackChain(.logo, signedIn: true) == [.logo, .clock])
        #expect(R.fallbackChain(.logo, signedIn: false) == [.logo, .clock])
        #expect(R.fallbackChain(.clock, signedIn: true) == [.clock])
        #expect(R.fallbackChain(.clock, signedIn: false) == [.clock])
        #expect(R.fallbackChain(.off, signedIn: true) == [])
        #expect(R.fallbackChain(.off, signedIn: false) == [])
    }

    @Test
    func `continue caption`() {
        let min: Int = 600_000_000
        let ep = ScreensaverRules.continueCaption(
            seriesName: "Severance", name: "Hello", season: 2, episode: 5, runTimeTicks: 60 * min, positionTicks: 26 * min
        )
        #expect(ep.title == "Severance")
        #expect(ep.detail == "S2 E5 · 34 min left")
        #expect(ep.progress == 26.0 / 60.0)

        let movie = ScreensaverRules.continueCaption(
            seriesName: nil, name: "Dune", season: nil, episode: nil, runTimeTicks: nil, positionTicks: nil
        )
        #expect(movie.title == "Dune")
        #expect(movie.detail == "")
        #expect(movie.progress == nil)

        let past = ScreensaverRules.continueCaption(
            seriesName: nil, name: "Dune", season: nil, episode: nil, runTimeTicks: 60 * min, positionTicks: 70 * min
        )
        #expect(past.progress == 1)
        #expect(past.detail == "")

        let rounded = ScreensaverRules.continueCaption(
            seriesName: nil, name: "Dune", season: nil, episode: nil, runTimeTicks: 60 * min, positionTicks: 26 * min + 1
        )
        #expect(rounded.detail == "34 min left")
    }

    @Test
    func `should start`() {
        typealias R = ScreensaverRules
        let t = ScreensaverStartAfter.five.interval
        #expect(R.shouldStart(idleFor: t, startAfter: .five, mode: .landscapes, isPlaying: false, isShowing: false))
        #expect(!R.shouldStart(idleFor: t - 1, startAfter: .five, mode: .landscapes, isPlaying: false, isShowing: false))
        #expect(!R.shouldStart(idleFor: t, startAfter: .five, mode: .landscapes, isPlaying: true, isShowing: false))
        #expect(!R.shouldStart(idleFor: t, startAfter: .five, mode: .landscapes, isPlaying: false, isShowing: true))
        #expect(!R.shouldStart(idleFor: t, startAfter: .five, mode: .off, isPlaying: false, isShowing: false))
    }

    @Test
    func `holds tvOS off until a minute past start after`() {
        typealias R = ScreensaverRules
        let t = ScreensaverStartAfter.five.interval
        #expect(R.shouldHoldOff(idleFor: 0, startAfter: .five, mode: .landscapes))
        #expect(R.shouldHoldOff(idleFor: t, startAfter: .five, mode: .landscapes))
        #expect(R.shouldHoldOff(idleFor: t + R.startGrace - 1, startAfter: .five, mode: .clock))
        #expect(!R.shouldHoldOff(idleFor: t + R.startGrace, startAfter: .five, mode: .landscapes))
        #expect(!R.shouldHoldOff(idleFor: 0, startAfter: .five, mode: .off))
    }

    @Test
    func `should turn off`() {
        typealias R = ScreensaverRules
        #expect(!R.shouldTurnOff(shownFor: 1_000_000, turnOff: .never))
        #expect(R.shouldTurnOff(shownFor: 3600, turnOff: .oneHour))
        #expect(!R.shouldTurnOff(shownFor: 3599, turnOff: .oneHour))
    }

    @Test
    func `goes dark a minute past the Apple TV's longest delay`() {
        typealias R = ScreensaverRules
        #expect(R.darkAfterTurnOff == 31 * 60)
        #expect(!R.shouldGoDark(turnedOffFor: 0))
        #expect(!R.shouldGoDark(turnedOffFor: 30 * 60))
        #expect(R.shouldGoDark(turnedOffFor: 31 * 60))
    }

    @Test
    func `defaults and titles`() {
        #expect(ScreensaverStartAfter.default == .five)
        #expect(ScreensaverInterval.default == .thirty)
        #expect(ScreensaverLoop.default == .every30)
        #expect(ScreensaverTurnOff.default == .oneHour)
        #expect(ScreensaverStartAfter.allCases.map(\.interval) == [120, 300, 600, 900, 1800])
        #expect(ScreensaverStartAfter.allCases.map(\.title) == ["2 minutes", "5 minutes", "10 minutes", "15 minutes", "30 minutes"])
        #expect(ScreensaverInterval.allCases.map(\.seconds) == [15, 30, 60, 120])
        #expect(ScreensaverInterval.allCases.map(\.title) == ["15 seconds", "30 seconds", "1 minute", "2 minutes"])
        #expect(ScreensaverLoop.allCases.map(\.title) == ["Continuously", "Every 30 seconds"])
        #expect(ScreensaverTurnOff.allCases.map(\.interval) == [1800, 3600, 7200, 14400, nil])
        #expect(ScreensaverTurnOff.allCases.map(\.title) == ["30 minutes", "1 hour", "2 hours", "4 hours", "Never"])
        #expect(ScreensaverMode.allCases.map(\.title)
            == ["Landscapes", "Library items", "Continue watching", "Starkfin logo", "Clock only", "Off"])
        #expect(ScreensaverMode.allCases.map { ScreensaverRules.defaultMotion(for: $0) } == [false, true, true, true, false, false])
        #expect(ScreensaverMode.landscapes.id == "landscapes")
    }
}
