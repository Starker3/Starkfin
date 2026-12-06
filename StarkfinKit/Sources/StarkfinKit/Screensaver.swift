//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

public enum ScreensaverMode: String, CaseIterable, Identifiable, Sendable {
    case landscapes
    case library
    case continueWatching
    case logo
    case clock
    case off

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .landscapes: "Landscapes"
        case .library: "Library items"
        case .continueWatching: "Continue watching"
        case .logo: "Starkfin logo"
        case .clock: "Clock only"
        case .off: "Off"
        }
    }
}

public enum ScreensaverStartAfter: String, CaseIterable, Identifiable, Sendable {
    case two
    case five
    case ten
    case fifteen
    case thirty

    public static let `default`: ScreensaverStartAfter = .five

    public var id: String {
        rawValue
    }

    public var interval: TimeInterval {
        switch self {
        case .two: 120
        case .five: 300
        case .ten: 600
        case .fifteen: 900
        case .thirty: 1800
        }
    }

    public var title: String {
        switch self {
        case .two: "2 minutes"
        case .five: "5 minutes"
        case .ten: "10 minutes"
        case .fifteen: "15 minutes"
        case .thirty: "30 minutes"
        }
    }
}

public enum ScreensaverInterval: String, CaseIterable, Identifiable, Sendable {
    case fifteen
    case thirty
    case sixty
    case oneTwenty

    public static let `default`: ScreensaverInterval = .thirty

    public var id: String {
        rawValue
    }

    public var seconds: TimeInterval {
        switch self {
        case .fifteen: 15
        case .thirty: 30
        case .sixty: 60
        case .oneTwenty: 120
        }
    }

    public var title: String {
        switch self {
        case .fifteen: "15 seconds"
        case .thirty: "30 seconds"
        case .sixty: "1 minute"
        case .oneTwenty: "2 minutes"
        }
    }
}

public enum ScreensaverLoop: String, CaseIterable, Identifiable, Sendable {
    case continuous
    case every30

    public static let `default`: ScreensaverLoop = .every30

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .continuous: "Continuously"
        case .every30: "Every 30 seconds"
        }
    }
}

public enum ScreensaverTurnOff: String, CaseIterable, Identifiable, Sendable {
    case thirtyMinutes
    case oneHour
    case twoHours
    case fourHours
    case never

    public static let `default`: ScreensaverTurnOff = .oneHour

    public var id: String {
        rawValue
    }

    /// Nil for never.
    public var interval: TimeInterval? {
        switch self {
        case .thirtyMinutes: 1800
        case .oneHour: 3600
        case .twoHours: 7200
        case .fourHours: 14400
        case .never: nil
        }
    }

    public var title: String {
        switch self {
        case .thirtyMinutes: "30 minutes"
        case .oneHour: "1 hour"
        case .twoHours: "2 hours"
        case .fourHours: "4 hours"
        case .never: "Never"
        }
    }
}

public enum ScreensaverCorner: String, Sendable, Codable {
    case topLeft = "top-left"
    case topRight = "top-right"
    case bottomLeft = "bottom-left"
    case bottomRight = "bottom-right"
}

public enum ScreensaverClockPlacement: Equatable, Sendable {
    case corner(ScreensaverCorner)
    case random
}

public struct ScreensaverPlacement: Equatable, Sendable {

    public let clock: ScreensaverClockPlacement
    public let caption: ScreensaverCorner?

    public init(clock: ScreensaverClockPlacement, caption: ScreensaverCorner?) {
        self.clock = clock
        self.caption = caption
    }
}

public enum ScreensaverRules {

    public static func defaultMotion(for mode: ScreensaverMode) -> Bool {
        switch mode {
        case .library, .continueWatching, .logo: true
        case .landscapes, .clock, .off: false
        }
    }

    public static func fallbackChain(_ mode: ScreensaverMode, signedIn: Bool) -> [ScreensaverMode] {
        switch mode {
        case .off: return []
        case .clock: return [.clock]
        case .logo: return [.logo, .clock]
        case .continueWatching, .library, .landscapes:
            guard signedIn else { return [.landscapes, .clock] }

            switch mode {
            case .continueWatching: return [.continueWatching, .library, .landscapes, .clock]
            case .library: return [.library, .landscapes, .clock]
            default: return [.landscapes, .library, .clock]
            }
        }
    }

    /// Photo values only apply to landscapes; the clock sits in a top corner there.
    public static func placement(
        for mode: ScreensaverMode,
        photoClock: ScreensaverCorner? = nil,
        photoCaption: ScreensaverCorner? = nil
    ) -> ScreensaverPlacement {
        switch mode {
        case .landscapes:
            let clock: ScreensaverCorner = photoClock == .topLeft || photoClock == .topRight ? photoClock! : .topRight
            let side: ScreensaverCorner = clock == .topLeft ? .bottomLeft : .bottomRight
            let caption: ScreensaverCorner = photoCaption == .bottomLeft || photoCaption == .bottomRight ? photoCaption! : side
            return ScreensaverPlacement(clock: .corner(clock), caption: caption)

        case .library, .continueWatching:
            return ScreensaverPlacement(clock: .corner(.topRight), caption: .bottomLeft)

        case .logo:
            return ScreensaverPlacement(clock: .corner(.topLeft), caption: nil)

        case .clock, .off:
            return ScreensaverPlacement(clock: .random, caption: nil)
        }
    }

    private static let offsets: [(x: Int, y: Int)] = [
        (0, 0), (3, -2), (-4, 3), (5, 4), (-2, -5), (6, -1), (-6, 2), (1, 6), (-3, -3), (4, 1),
    ]

    public static func burnInOffset(minute: Int) -> (x: Int, y: Int) {
        let n = offsets.count
        return offsets[((minute % n) + n) % n]
    }

    private static let ticksPerMinute = 600_000_000

    public static func continueCaption(
        seriesName: String?,
        name: String?,
        season: Int?,
        episode: Int?,
        runTimeTicks: Int?,
        positionTicks: Int?
    ) -> (title: String, detail: String, progress: Double?) {
        let run = runTimeTicks ?? 0
        let pos = positionTicks ?? 0
        let left: Int? = run > 0 ? Int((Double(run - pos) / Double(ticksPerMinute)).rounded(.up)) : nil
        let leftText = (left ?? 0) > 0 ? "\(left!) min left" : ""
        let progress: Double? = run > 0 ? min(max(Double(pos) / Double(run), 0), 1) : nil

        if let seriesName, !seriesName.isEmpty {
            let ep = season != nil && episode != nil ? "S\(season!) E\(episode!)" : ""
            let detail = [ep, leftText].filter { !$0.isEmpty }.joined(separator: " · ")
            return (seriesName, detail, progress)
        }
        return (name ?? "", leftText, progress)
    }

    public static func shouldStart(
        idleFor: TimeInterval,
        startAfter: ScreensaverStartAfter,
        mode: ScreensaverMode,
        isPlaying: Bool,
        isShowing: Bool
    ) -> Bool {
        guard mode != .off, !isPlaying, !isShowing else { return false }

        return idleFor >= startAfter.interval
    }

    /// How long past Start after Starkfin holds tvOS's screensaver off if its own hasn't started.
    public static let startGrace: TimeInterval = 60

    /// Before it shows: Starkfin holds tvOS's screensaver off while idle, so its own starts before Aerials even
    /// when both use the same delay. It lets go a minute past Start after, so a screensaver that fails to start
    /// never keeps the Apple TV awake.
    public static func shouldHoldOff(idleFor: TimeInterval, startAfter: ScreensaverStartAfter, mode: ScreensaverMode) -> Bool {
        mode != .off && idleFor < startAfter.interval + startGrace
    }

    /// Turn off after: Starkfin stops holding tvOS off, and the Apple TV's own screensaver takes over after the
    /// Apple TV's own delay. Ours keeps showing until then.
    public static func shouldTurnOff(shownFor: TimeInterval, turnOff: ScreensaverTurnOff) -> Bool {
        guard let interval = turnOff.interval else { return false }

        return shownFor >= interval
    }

    /// The Apple TV's longest screensaver delay is 30 minutes. If its screensaver hasn't taken over a minute after
    /// that (it's set to Never, or tvOS didn't start it), ours fades to black.
    public static let darkAfterTurnOff: TimeInterval = 31 * 60

    public static func shouldGoDark(turnedOffFor: TimeInterval) -> Bool {
        turnedOffFor >= darkAfterTurnOff
    }
}

/// Shuffled rounds: each id once per round, and no repeat across a round boundary.
public struct ScreensaverShuffle: Sendable {

    private let all: [String]
    private var round: [String] = []
    private var last: String?
    private let random: @Sendable () -> Double

    public init(ids: [String], avoidFirst: String? = nil, random: @escaping @Sendable () -> Double) {
        self.all = ids
        self.last = avoidFirst
        self.random = random
    }

    public mutating func next() -> String? {
        guard !all.isEmpty else { return nil }

        if round.isEmpty {
            refill()
        }
        let id = round.removeFirst()
        last = id
        return id
    }

    private mutating func refill() {
        round = all
        if round.count > 1 {
            for i in stride(from: round.count - 1, to: 0, by: -1) {
                let j = min(Int(random() * Double(i + 1)), i)
                round.swapAt(i, j)
            }
            if round[0] == last {
                round.swapAt(0, 1)
            }
        }
    }
}
