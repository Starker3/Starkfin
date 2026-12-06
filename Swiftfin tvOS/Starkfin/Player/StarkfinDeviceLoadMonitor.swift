//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Darwin
import Foundation
import Logging

/// How loaded the Apple TV is, sampled every 10 s while the app runs (NER-887). A sample is a few Mach
/// calls. A line goes to the in-app log once a minute, so a stall leaves the load before it on record.
@MainActor
final class StarkfinDeviceLoadMonitor {

    static let shared = StarkfinDeviceLoadMonitor()

    static let interval: Duration = .seconds(10)
    private static let kept = 12
    private static let logEvery = 6

    /// Oldest first, the last two minutes.
    private(set) var recent: [DeviceLoad] = []

    private let logger = Logger.swiftfin()
    private let cores = ProcessInfo.processInfo.activeProcessorCount
    private var task: Task<Void, Never>?
    private var last: (ticks: CPUTicks, appCPU: Double, uptime: TimeInterval)?
    private var samplesSinceLog = 0

    private init() {}

    func start() {
        guard task == nil else { return }

        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    private func sample() {
        let uptime = ProcessInfo.processInfo.systemUptime
        let appCPU = Self.appCPUSeconds()
        guard let ticks = Self.deviceTicks() else { return }

        defer { last = (ticks, appCPU, uptime) }
        guard let last,
              let cpu = DeviceLoad.cpu(
                  from: last.ticks,
                  to: ticks,
                  appCPUSeconds: appCPU - last.appCPU,
                  elapsedSeconds: uptime - last.uptime,
                  cores: cores
              )
        else { return }

        let load = DeviceLoad(
            othersPercent: cpu.othersPercent,
            appPercent: cpu.appPercent,
            appHeadroomMB: Int(os_proc_available_memory() / 1_048_576),
            thermal: DeviceThermalState(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .nominal
        )

        recent.append(load)
        if recent.count > Self.kept {
            recent.removeFirst(recent.count - Self.kept)
        }

        samplesSinceLog += 1
        if samplesSinceLog >= Self.logEvery {
            samplesSinceLog = 0
            logger.info("Device load: \(Self.describe(load, devicePercent: cpu.devicePercent))")
        }
    }

    static func describe(_ load: DeviceLoad, devicePercent: Int? = nil) -> String {
        let device = devicePercent.map { "device \($0)%, " } ?? ""
        return "\(device)app \(load.appPercent)%, others \(load.othersPercent)%, "
            + "app headroom \(load.appHeadroomMB) MB, thermal \(load.thermal)"
    }

    // MARK: Mach

    private static func deviceTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)

        return CPUTicks(busy: user + system + nice, total: user + system + nice + idle)
    }

    private static func appCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)

        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }
}
