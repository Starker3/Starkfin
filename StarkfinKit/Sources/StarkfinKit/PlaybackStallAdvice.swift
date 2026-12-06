//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Whole-device CPU ticks, summed over all cores (`HOST_CPU_LOAD_INFO`). Busy is user + system + nice.
public struct CPUTicks: Equatable, Sendable {

    public var busy: UInt64
    public var total: UInt64

    public init(busy: UInt64, total: UInt64) {
        self.busy = busy
        self.total = total
    }
}

/// `ProcessInfo.ThermalState`, mirrored so the rules can be tested off the device.
public enum DeviceThermalState: Int, Comparable, Sendable {

    case nominal
    case fair
    case serious
    case critical

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// One sample of how loaded the Apple TV is. CPU shares are of all cores together.
public struct DeviceLoad: Equatable, Sendable {

    /// CPU used by everything except Starkfin: tvOS, the home hub, other apps.
    public var othersPercent: Int
    public var appPercent: Int
    /// How much more memory Starkfin can use before tvOS ends it (`os_proc_available_memory`). 0 is unknown:
    /// the simulator always reports 0.
    public var appHeadroomMB: Int
    public var thermal: DeviceThermalState

    public init(othersPercent: Int, appPercent: Int, appHeadroomMB: Int, thermal: DeviceThermalState) {
        self.othersPercent = othersPercent
        self.appPercent = appPercent
        self.appHeadroomMB = appHeadroomMB
        self.thermal = thermal
    }

    public struct CPU: Equatable, Sendable {

        public var devicePercent: Int
        public var appPercent: Int
        public var othersPercent: Int
    }

    /// CPU shares between two tick readings. `appCPUSeconds` is the CPU time Starkfin used in between
    /// (`getrusage`). `nil` when no ticks or time passed, or the counters went back.
    public static func cpu(
        from earlier: CPUTicks,
        to later: CPUTicks,
        appCPUSeconds: Double,
        elapsedSeconds: Double,
        cores: Int
    ) -> CPU? {
        guard later.total > earlier.total, later.busy >= earlier.busy, elapsedSeconds > 0, cores > 0 else { return nil }

        let device = Double(later.busy - earlier.busy) / Double(later.total - earlier.total) * 100
        let app = max(0, appCPUSeconds) / (elapsedSeconds * Double(cores)) * 100

        return CPU(
            devicePercent: Int(device.rounded()),
            appPercent: Int(app.rounded()),
            othersPercent: Int(max(0, device - app).rounded())
        )
    }
}

/// What the player shows while playback waits for data.
public enum StallNotice: Equatable, Sendable {

    case none
    /// A spinner, no reason given.
    case waiting
    case serverUnreachable
    case deviceBusy

    public var message: String? {
        switch self {
        case .none, .waiting:
            nil
        case .serverUnreachable:
            "Can't reach the server. Reconnecting…"
        case .deviceBusy:
            "Your Apple TV is busy. Restarting it may help."
        }
    }
}

/// When a stalled player shows a spinner and what it says about why (NER-887).
public enum PlaybackStallAdvice {

    public static let spinnerDelay: Duration = .seconds(3)
    public static let reasonDelay: Duration = .seconds(10)

    /// Everything else's average CPU over the recent samples. One pinned core on the A10X is 33%; the
    /// highest seen on the living room TV, during a camera burst, was 26%.
    public static let busyOthersPercent = 45
    public static let lowHeadroomMB = 150
    /// Samples averaged: 30 s at one every 10 s.
    public static let recentSamples = 3

    /// Loaded enough to explain a stall: everything else's CPU is high, or the latest sample is hot or
    /// short of memory.
    public static func isBusy(_ loads: [DeviceLoad]) -> Bool {
        let recent = loads.suffix(recentSamples)
        guard let latest = recent.last else { return false }

        let averageOthers = Double(recent.map(\.othersPercent).reduce(0, +)) / Double(recent.count)

        return averageOthers >= Double(busyOthersPercent)
            || latest.thermal >= .serious
            || (latest.appHeadroomMB > 0 && latest.appHeadroomMB < lowHeadroomMB)
    }

    /// - Parameters:
    ///   - stalledFor: How long playback has waited for data while the viewer wants it playing.
    ///   - serverReachable: The latest ping's answer; `nil` before one has come back.
    ///   - loads: Recent device samples, oldest first.
    public static func notice(stalledFor: Duration, serverReachable: Bool?, loads: [DeviceLoad]) -> StallNotice {
        guard stalledFor >= spinnerDelay else { return .none }
        guard stalledFor >= reasonDelay else { return .waiting }

        if serverReachable == false {
            return .serverUnreachable
        }

        return isBusy(loads) ? .deviceBusy : .waiting
    }

    /// The player's failure alert: says so when the server didn't answer, otherwise `fallback`.
    public static func failureMessage(serverReachable: Bool?, fallback: String) -> String {
        serverReachable == false
            ? "Can't reach the server. Check the server and network, then try again."
            : fallback
    }
}
