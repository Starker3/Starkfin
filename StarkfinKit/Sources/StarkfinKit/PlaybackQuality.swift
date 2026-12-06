//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// Video quality (NER-793): the ladder in the player panel, which choices are remembered for whom,
// how playback starts, and how long one bitrate test serves.

/// One step of the quality ladder. `nil` limits mean the file as it is (Original).
public struct QualityOption: Equatable, Hashable, Identifiable, Sendable {

    public let id: String
    public let title: String
    /// Bits per second the server may send, or `nil` for no limit.
    public let maxBitrate: Int?
    /// Lines of video, or `nil` for no limit.
    public let maxHeight: Int?

    public init(id: String, title: String, maxBitrate: Int?, maxHeight: Int?) {
        self.id = id
        self.title = title
        self.maxBitrate = maxBitrate
        self.maxHeight = maxHeight
    }

    public var isOriginal: Bool {
        maxBitrate == nil && maxHeight == nil
    }
}

public enum QualityLadder {

    public static let original = QualityOption(id: "original", title: "Original", maxBitrate: nil, maxHeight: nil)

    /// Original, then a short ladder. The bitrates are steps the app's bitrate setting already has, so the
    /// server gets the same limits as a setting would give it.
    public static let options: [QualityOption] = [
        original,
        step(height: 1080, bitrate: 20_000_000),
        step(height: 1080, bitrate: 10_000_000),
        step(height: 720, bitrate: 6_000_000),
        step(height: 720, bitrate: 3_000_000),
        step(height: 480, bitrate: 1_500_000),
    ]

    private static func step(height: Int, bitrate: Int) -> QualityOption {
        QualityOption(
            id: "\(height)p-\(bitrate)",
            title: "\(height)p · \(bitrateTitle(bitrate))",
            maxBitrate: bitrate,
            maxHeight: height
        )
    }

    /// "20 Mbps", "1.5 Mbps".
    public static func bitrateTitle(_ bitrate: Int) -> String {
        let mbps = Double(bitrate) / 1_000_000
        let text = mbps == mbps.rounded() ? String(Int(mbps)) : String(format: "%.1f", mbps)
        return "\(text) Mbps"
    }

    public static func option(id: String) -> QualityOption? {
        options.first { $0.id == id }
    }

    /// The step the current limits match, or `nil` when they match none (Auto, or a setting off the ladder).
    /// A bitrate limit at or above the app's "Maximum" with no height limit is Original.
    public static func option(maxBitrate: Int?, maxHeight: Int?) -> QualityOption? {
        let bitrate: Int? = maxBitrate.flatMap { value in value >= originalBitrateFloor ? nil : value }
        let height: Int? = maxHeight.flatMap { value in value > 0 ? value : nil }

        return options.first { $0.maxBitrate == bitrate && $0.maxHeight == height }
    }

    /// Upstream's "Maximum" bitrate (360 Mbps) stands for no limit.
    public static let originalBitrateFloor = 360_000_000

    /// The best step a measured line carries: the highest bitrate at or under the measurement, or the
    /// lowest step when even that is too much.
    public static func suggestion(forMeasuredBitrate measured: Int) -> QualityOption {
        let steps = options.filter { !$0.isOriginal }

        return steps.first { ($0.maxBitrate ?? 0) <= measured } ?? steps.last ?? original
    }
}

/// What a remembered choice is attached to.
public enum QualityScope: Equatable, Sendable {

    /// This file.
    case movie
    /// Every episode of the season.
    case season

    public var rememberedCaption: String {
        switch self {
        case .movie: "Remembered for this movie"
        case .season: "Remembered for this season"
        }
    }
}

public enum QualityMemory {

    /// Where a choice is kept: an episode's season, otherwise the item itself. Live TV and items without
    /// an id remember nothing. An episode the server gives no season for is remembered on its own.
    public static func key(isEpisode: Bool, isLiveStream: Bool, itemID: String?, seasonID: String?) -> String? {
        guard !isLiveStream, let itemID, !itemID.isEmpty else { return nil }

        if isEpisode, let seasonID, !seasonID.isEmpty {
            return "season:\(seasonID)"
        }

        return "item:\(itemID)"
    }

    public static func scope(forKey key: String) -> QualityScope {
        key.hasPrefix("season:") ? .season : .movie
    }
}

/// A profile's remembered choices, newest last. Stored per profile on the TV.
public struct QualityChoices: Codable, Equatable, Sendable {

    public struct Entry: Codable, Equatable, Sendable {

        public var key: String
        public var optionID: String

        public init(key: String, optionID: String) {
            self.key = key
            self.optionID = optionID
        }
    }

    /// Oldest entries go once a profile has remembered this many.
    public static let limit = 200

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public func optionID(forKey key: String) -> String? {
        entries.last { $0.key == key }?.optionID
    }

    public func option(forKey key: String) -> QualityOption? {
        optionID(forKey: key).flatMap(QualityLadder.option(id:))
    }

    public mutating func remember(_ optionID: String, forKey key: String) {
        entries.removeAll { $0.key == key }
        entries.append(Entry(key: key, optionID: optionID))

        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
        }
    }

    /// A stream at `optionID` failed before it started: forgets it if it is the choice remembered for
    /// `key`, so the next play starts at the profile's setting instead of failing the same way. A choice
    /// made since (or none) stays as it is. Returns whether anything was forgotten.
    @discardableResult
    public mutating func forget(_ optionID: String, forKey key: String) -> Bool {
        guard self.optionID(forKey: key) == optionID else { return false }

        entries.removeAll { $0.key == key }
        return true
    }
}

public enum StartQuality {

    /// The profile's quality setting (Settings > Advanced > Video Player > Playback quality).
    public enum DefaultSetting: Equatable, Sendable {

        /// Test the line and let the server convert when it says so.
        case auto
        /// The file as it is ("Maximum").
        case original
        /// A fixed bitrate limit.
        case fixed
    }

    public enum Decision: Equatable, Sendable {

        /// Start as the setting says, with no remembered choice.
        case playDefault
        /// A remembered choice for this file or season.
        case play(QualityOption)
        /// The setting is Original but the measured line is slower than the file: ask before playing.
        case ask(suggested: QualityOption)
    }

    /// A remembered choice always wins and never asks. Auto and a fixed bitrate keep upstream's behaviour.
    /// Original asks only when both numbers are known and the line measured slower than the file;
    /// without a measurement (the test failed) Original plays as chosen.
    public static func decide(
        remembered: QualityOption?,
        setting: DefaultSetting,
        fileBitrate: Int?,
        measuredBitrate: Int?
    ) -> Decision {
        if let remembered {
            return .play(remembered)
        }

        guard setting == .original, let fileBitrate, let measuredBitrate, fileBitrate > 0 else {
            return .playDefault
        }

        if measuredBitrate < fileBitrate {
            return .ask(suggested: QualityLadder.suggestion(forMeasuredBitrate: measuredBitrate))
        }

        return .playDefault
    }

    /// Whether the start rules need the line measured: Original with nothing remembered and a file bitrate
    /// to compare it with. Without the file's bitrate no measurement can change the decision, so none is
    /// taken (NER-820). Auto's test is upstream's, for the server limit, and runs after these rules.
    public static func needsMeasurement(remembered: QualityOption?, setting: DefaultSetting, fileBitrate: Int?) -> Bool {
        guard remembered == nil, setting == .original, let fileBitrate else { return false }

        return fileBitrate > 0
    }
}

/// Upstream's bitrate test (`GET /Playback/BitrateTest`): how long one may take, and what its bytes say.
public enum BitrateTest {

    /// A test still running after this is given up, so a stalled server can't hold a play for long
    /// (NER-820). The regular 5 MB test takes about five seconds on the TV.
    public static let timeoutSeconds: Double = 8

    public static var timeout: Duration {
        .seconds(timeoutSeconds)
    }

    /// Upstream's formula: the bits received over the seconds they took, kept within `range`.
    public static func bitrate(bytes: Int, seconds: Double, range: ClosedRange<Int>) -> Int {
        let measured = Double(bytes * 8) / max(seconds, 0.001)

        return Int(min(max(measured, Double(range.lowerBound)), Double(range.upperBound)))
    }

    /// What a test that ran out of time still says: the line carried at most the test's bytes in the time
    /// allowed. Auto plays with that limit rather than wait longer; it isn't cached, so the next play
    /// measures again.
    public static func limitAfterTimeout(bytes: Int, range: ClosedRange<Int>) -> Int {
        bitrate(bytes: bytes, seconds: timeoutSeconds, range: range)
    }
}

/// One bitrate test result serves every play for a while, so starting doesn't wait on a test each time.
public struct BitrateTestCache: Equatable, Sendable {

    /// Fifteen minutes: long enough for an evening's episodes to start without a test, short enough that
    /// a line that got slower is noticed before the next one.
    public static let lifetime: TimeInterval = 15 * 60

    public let bitrate: Int
    public let measuredAt: Date

    public init(bitrate: Int, measuredAt: Date) {
        self.bitrate = bitrate
        self.measuredAt = measuredAt
    }

    public func value(at now: Date, lifetime: TimeInterval = BitrateTestCache.lifetime) -> Int? {
        let age = now.timeIntervalSince(measuredAt)
        guard age >= 0, age < lifetime else { return nil }

        return bitrate
    }
}
