//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinCast

/// Time that moves only when a test says so.
@MainActor
final class ManualScheduler: CastScheduler {

    private struct Item {
        let due: Duration
        let order: Int
        let timer: CastTimer
        let work: @MainActor () -> Void
    }

    private(set) var now: Duration = .zero
    private var items: [Item] = []
    private var counter = 0

    func schedule(after delay: Duration, _ work: @escaping @MainActor () -> Void) -> CastTimer {
        let timer = CastTimer()
        counter += 1
        items.append(Item(due: now + delay, order: counter, timer: timer, work: work))
        return timer
    }

    /// Runs every timer due within `duration`, in time order, then sets the clock to the end.
    func advance(by duration: Duration) {
        let target = now + duration

        while let next = items
            .filter({ !$0.timer.isCancelled && $0.due <= target })
            .min(by: { ($0.due, $0.order) < ($1.due, $1.order) })
        {
            items.removeAll { $0.order == next.order }
            now = next.due
            next.work()
        }

        now = target
        items.removeAll { $0.timer.isCancelled }
    }
}

/// A Chromecast connection the test drives: it records what the library sends and delivers what the test says.
@MainActor
final class FakeTransport: CastTransport {

    var onEvent: ((CastTransportEvent) -> Void)?
    /// When set, `open()` fails at once, like a Chromecast that's gone.
    var failsOnOpen = false

    private(set) var isOpened = false
    private(set) var isClosed = false
    private(set) var sent: [CastMessage] = []
    private var decoder = CastFrameDecoder()

    func open() {
        isOpened = true
        if failsOnOpen {
            onEvent?(.closed(.connectionFailed))
        }
    }

    func send(_ data: Data) {
        sent += try! decoder.append(data)
    }

    func close() {
        isClosed = true
    }

    // MARK: Test side

    func becomeReady() {
        onEvent?(.ready)
    }

    func deliver(_ json: String, namespace: String, from source: String = "receiver-0", to destination: String = "*") {
        let message = CastMessage(sourceID: source, destinationID: destination, namespace: namespace, payload: .string(json))
        onEvent?(.received(CastFrame.encode(message)))
    }

    func deliverRaw(_ data: Data) {
        onEvent?(.received(data))
    }

    func drop() {
        onEvent?(.closed(.connectionFailed))
    }

    /// The JSON of each message sent in `namespace`, in order.
    func sentJSON(_ namespace: String) -> [[String: Any]] {
        sent.filter { $0.namespace == namespace }.compactMap { message in
            guard case let .string(text) = message.payload else { return nil }

            return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        }
    }

    /// The messages sent in `namespace` whose `type` is `type`, with their destinations.
    func sent(_ type: String, in namespace: String) -> [(destination: String, json: [String: Any])] {
        sent.filter { $0.namespace == namespace }.compactMap { message in
            guard case let .string(text) = message.payload,
                  let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  json["type"] as? String == type else { return nil }

            return (message.destinationID, json)
        }
    }
}
