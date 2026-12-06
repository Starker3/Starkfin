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

struct PlaybackQualityTests {

    private let p1080at20 = QualityLadder.option(id: "1080p-20000000")!
    private let p720at6 = QualityLadder.option(id: "720p-6000000")!
    private let p480 = QualityLadder.option(id: "480p-1500000")!

    // MARK: Ladder

    @Test
    func `ladder is Original then five steps, each with its bitrate`() {
        #expect(QualityLadder.options.first == QualityLadder.original)
        #expect(QualityLadder.options.map(\.title) == [
            "Original",
            "1080p · 20 Mbps",
            "1080p · 10 Mbps",
            "720p · 6 Mbps",
            "720p · 3 Mbps",
            "480p · 1.5 Mbps",
        ])
        #expect(QualityLadder.options.dropFirst().allSatisfy { $0.maxBitrate != nil && $0.maxHeight != nil })
    }

    @Test
    func `ladder bitrates go down and ids are unique`() {
        let bitrates = QualityLadder.options.compactMap(\.maxBitrate)
        #expect(bitrates == bitrates.sorted(by: >))
        #expect(Set(QualityLadder.options.map(\.id)).count == QualityLadder.options.count)
    }

    @Test
    func `current limits map back to a step`() {
        #expect(QualityLadder.option(maxBitrate: 6_000_000, maxHeight: 720) == p720at6)
        #expect(QualityLadder.option(maxBitrate: 360_000_000, maxHeight: 0) == QualityLadder.original)
        #expect(QualityLadder.option(maxBitrate: nil, maxHeight: nil) == QualityLadder.original)
        // Auto (0) and settings off the ladder match nothing.
        #expect(QualityLadder.option(maxBitrate: 0, maxHeight: 0) == nil)
        #expect(QualityLadder.option(maxBitrate: 8_000_000, maxHeight: 0) == nil)
        #expect(QualityLadder.option(maxBitrate: 6_000_000, maxHeight: 1080) == nil)
    }

    @Test
    func `suggestion is the best step the line carries`() {
        #expect(QualityLadder.suggestion(forMeasuredBitrate: 25_000_000) == p1080at20)
        #expect(QualityLadder.suggestion(forMeasuredBitrate: 7_000_000) == p720at6)
        #expect(QualityLadder.suggestion(forMeasuredBitrate: 6_000_000) == p720at6)
        #expect(QualityLadder.suggestion(forMeasuredBitrate: 500_000) == p480)
    }

    // MARK: Remembering

    @Test
    func `a movie remembers on its file and an episode on its season`() {
        #expect(QualityMemory.key(isEpisode: false, isLiveStream: false, itemID: "m1", seasonID: nil) == "item:m1")
        #expect(QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e1", seasonID: "s1") == "season:s1")
        #expect(QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e1", seasonID: nil) == "item:e1")
        #expect(QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e1", seasonID: "") == "item:e1")
        #expect(QualityMemory.key(isEpisode: false, isLiveStream: true, itemID: "c1", seasonID: nil) == nil)
        #expect(QualityMemory.key(isEpisode: false, isLiveStream: false, itemID: nil, seasonID: nil) == nil)
        #expect(QualityMemory.scope(forKey: "season:s1") == .season)
        #expect(QualityMemory.scope(forKey: "item:m1") == .movie)
    }

    @Test
    func `a choice carries into the next episode of the season but not a new season`() throws {
        var choices = QualityChoices()
        choices.remember(p720at6.id, forKey: "season:s1")

        let nextEpisode = try #require(QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e2", seasonID: "s1"))
        let newSeason = try #require(QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e3", seasonID: "s2"))
        #expect(choices.option(forKey: nextEpisode) == p720at6)
        #expect(choices.option(forKey: newSeason) == nil)
    }

    @Test
    func `other titles use the default and a new choice replaces the old one`() {
        var choices = QualityChoices()
        choices.remember(p720at6.id, forKey: "item:m1")
        #expect(choices.option(forKey: "item:m2") == nil)

        choices.remember(QualityLadder.original.id, forKey: "item:m1")
        #expect(choices.option(forKey: "item:m1") == QualityLadder.original)
        #expect(choices.entries.count == 1)
    }

    @Test
    func `a remembered choice whose stream fails is forgotten, but not another one`() {
        var choices = QualityChoices()
        choices.remember(p720at6.id, forKey: "season:s1")
        choices.remember(p480.id, forKey: "item:m1")

        let otherStep = choices.forget(p1080at20.id, forKey: "season:s1")
        #expect(!otherStep)
        #expect(choices.option(forKey: "season:s1") == p720at6)
        let otherTitle = choices.forget(p720at6.id, forKey: "item:m2")
        #expect(!otherTitle)

        let failedStep = choices.forget(p720at6.id, forKey: "season:s1")
        #expect(failedStep)
        #expect(choices.option(forKey: "season:s1") == nil)
        #expect(choices.option(forKey: "item:m1") == p480)
    }

    @Test
    func `an unknown stored id is treated as no choice`() {
        var choices = QualityChoices()
        choices.remember("gone", forKey: "item:m1")
        #expect(choices.option(forKey: "item:m1") == nil)
    }

    @Test
    func `the oldest choices go past the limit`() {
        var choices = QualityChoices()
        for index in 0 ..< (QualityChoices.limit + 5) {
            choices.remember(p480.id, forKey: "item:\(index)")
        }
        #expect(choices.entries.count == QualityChoices.limit)
        #expect(choices.option(forKey: "item:0") == nil)
        #expect(choices.option(forKey: "item:\(QualityChoices.limit + 4)") == p480)
    }

    @Test
    func `choices survive a round trip through JSON`() throws {
        var choices = QualityChoices()
        choices.remember(p1080at20.id, forKey: "season:s1")
        let data = try JSONEncoder().encode(choices)
        let decoded = try JSONDecoder().decode(QualityChoices.self, from: data)
        #expect(decoded == choices)
    }

    // MARK: Starting

    @Test
    func `a remembered choice plays without asking, whatever the setting or the line`() {
        #expect(StartQuality
            .decide(remembered: p480, setting: .original, fileBitrate: 17_400_000, measuredBitrate: 2_000_000) == .play(p480))
        #expect(StartQuality.decide(
            remembered: QualityLadder.original, setting: .original, fileBitrate: 17_400_000, measuredBitrate: 2_000_000
        ) == .play(QualityLadder.original))
        #expect(StartQuality.decide(remembered: p480, setting: .auto, fileBitrate: nil, measuredBitrate: nil) == .play(p480))
        #expect(!StartQuality.needsMeasurement(remembered: p480, setting: .original, fileBitrate: 17_400_000))
    }

    @Test
    func `auto and a fixed bitrate keep the default and never ask`() {
        #expect(StartQuality.decide(remembered: nil, setting: .auto, fileBitrate: 17_400_000, measuredBitrate: 2_000_000) == .playDefault)
        #expect(StartQuality.decide(remembered: nil, setting: .fixed, fileBitrate: 17_400_000, measuredBitrate: 2_000_000) == .playDefault)
        // Auto's test is upstream's, for the server limit, not the start rules'.
        #expect(!StartQuality.needsMeasurement(remembered: nil, setting: .auto, fileBitrate: 17_400_000))
        #expect(!StartQuality.needsMeasurement(remembered: nil, setting: .fixed, fileBitrate: 17_400_000))
    }

    @Test
    func `original asks when the line measured slower than the file`() {
        #expect(StartQuality.needsMeasurement(remembered: nil, setting: .original, fileBitrate: 17_400_000))
        #expect(StartQuality.decide(
            remembered: nil, setting: .original, fileBitrate: 17_400_000, measuredBitrate: 7_000_000
        ) == .ask(suggested: p720at6))
    }

    @Test
    func `original plays as chosen when the line is fast enough or nothing is known`() {
        #expect(StartQuality
            .decide(remembered: nil, setting: .original, fileBitrate: 17_400_000, measuredBitrate: 17_400_000) == .playDefault)
        #expect(StartQuality
            .decide(remembered: nil, setting: .original, fileBitrate: 17_400_000, measuredBitrate: 40_000_000) == .playDefault)
        #expect(StartQuality.decide(remembered: nil, setting: .original, fileBitrate: nil, measuredBitrate: 2_000_000) == .playDefault)
        #expect(StartQuality.decide(remembered: nil, setting: .original, fileBitrate: 17_400_000, measuredBitrate: nil) == .playDefault)
        #expect(StartQuality.decide(remembered: nil, setting: .original, fileBitrate: 0, measuredBitrate: 2_000_000) == .playDefault)
    }

    @Test
    func `an answer to the slow-line question is kept for the season or movie, so only a new one asks again`() throws {
        // Back on the question plays Original, and the app remembers that answer like a panel pick.
        var choices = QualityChoices()
        let episode1 = try #require(QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e1", seasonID: "s1"))
        choices.remember(QualityLadder.original.id, forKey: episode1)

        func start(_ key: String?) -> StartQuality.Decision {
            StartQuality.decide(
                remembered: key.flatMap(choices.option(forKey:)),
                setting: .original,
                fileBitrate: 17_400_000,
                measuredBitrate: 7_000_000
            )
        }

        // The next episode of the season plays the answer without asking (or testing the line).
        let episode2 = QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e2", seasonID: "s1")
        #expect(start(episode2) == .play(QualityLadder.original))
        // The same slow line asks again for a new season or another movie.
        let nextSeason = QualityMemory.key(isEpisode: true, isLiveStream: false, itemID: "e9", seasonID: "s2")
        #expect(start(nextSeason) == .ask(suggested: p720at6))
        let movie = QualityMemory.key(isEpisode: false, isLiveStream: false, itemID: "m1", seasonID: nil)
        #expect(start(movie) == .ask(suggested: p720at6))
    }

    @Test
    func `original skips the test when the file bitrate is unknown`() {
        #expect(!StartQuality.needsMeasurement(remembered: nil, setting: .original, fileBitrate: nil))
        #expect(!StartQuality.needsMeasurement(remembered: nil, setting: .original, fileBitrate: 0))
    }

    // MARK: Bitrate test cache

    @Test
    func `a test result serves plays for fifteen minutes`() {
        let measuredAt = Date(timeIntervalSince1970: 1000)
        let cache = BitrateTestCache(bitrate: 8_000_000, measuredAt: measuredAt)
        #expect(BitrateTestCache.lifetime == 15 * 60)
        #expect(cache.value(at: measuredAt) == 8_000_000)
        #expect(cache.value(at: measuredAt.addingTimeInterval(14 * 60)) == 8_000_000)
        #expect(cache.value(at: measuredAt.addingTimeInterval(15 * 60)) == nil)
        #expect(cache.value(at: measuredAt.addingTimeInterval(-1)) == nil)
    }

    // MARK: Bitrate test

    @Test
    func `a test gets a few seconds, and its bytes over the time they took are the bitrate`() {
        let range = 420_000 ... Int(Int32.max)
        #expect(BitrateTest.timeoutSeconds == 8)
        #expect(BitrateTest.timeout == .seconds(8))
        #expect(BitrateTest.bitrate(bytes: 5_000_000, seconds: 2.5, range: range) == 16_000_000)
        #expect(BitrateTest.bitrate(bytes: 5_000_000, seconds: 0, range: range) == Int(Int32.max))
        #expect(BitrateTest.bitrate(bytes: 1, seconds: 10, range: range) == 420_000)
    }

    @Test
    func `a test that ran out of time stands for the most the line could have carried`() {
        let range = 420_000 ... Int(Int32.max)
        #expect(BitrateTest.limitAfterTimeout(bytes: 5_000_000, range: range) == 5_000_000)
        #expect(BitrateTest.limitAfterTimeout(bytes: 10_000_000, range: range) == 10_000_000)
        #expect(BitrateTest.limitAfterTimeout(bytes: 100_000, range: range) == 420_000)
    }
}
