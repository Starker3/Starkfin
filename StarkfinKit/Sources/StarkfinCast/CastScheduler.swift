//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Time and timers for the Cast library. The app uses `MainCastScheduler`; tests use a manual one, so heartbeats,
/// timeouts and reconnects run without waiting.
@MainActor
public protocol CastScheduler: AnyObject {

    /// Time since an arbitrary start; only differences matter.
    var now: Duration { get }

    /// Runs `work` once after `delay`, unless the returned timer is cancelled first.
    func schedule(after delay: Duration, _ work: @escaping @MainActor () -> Void) -> CastTimer
}

@MainActor
public final class CastTimer {

    public private(set) var isCancelled = false
    private var onCancel: (() -> Void)?

    public init(onCancel: (() -> Void)? = nil) {
        self.onCancel = onCancel
    }

    public func cancel() {
        guard !isCancelled else { return }

        isCancelled = true
        onCancel?()
        onCancel = nil
    }
}

@MainActor
public final class MainCastScheduler: CastScheduler {

    public static let shared = MainCastScheduler()

    private let origin = ContinuousClock.now

    public init() {}

    public var now: Duration {
        ContinuousClock.now - origin
    }

    public func schedule(after delay: Duration, _ work: @escaping @MainActor () -> Void) -> CastTimer {
        let task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }

            work()
        }

        return CastTimer { task.cancel() }
    }
}

extension Duration {

    /// Seconds as a `Double`, for positions and rates.
    var castSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
