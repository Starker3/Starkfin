//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One command sent to the Chromecast, waiting for its reply (matched by `requestId`).
///
/// It finishes once: `onComplete` gets `nil` for a reply, or the error. A request that is cancelled, or whose session
/// ends while it waits, never calls `onComplete`; it just becomes finished. A request that couldn't be sent at all comes
/// back already finished, with `error` set and no `onComplete` call, so check `error` straight after sending.
@MainActor
public final class CastRequest {

    public let id: Int
    public private(set) var error: CastError?
    public private(set) var isFinished = false
    public var onComplete: ((CastError?) -> Void)?

    /// For the session's own receiver requests: the reply's JSON, before `onComplete`.
    var onReply: ((Data) -> Void)?
    var timer: CastTimer?
    var onCancel: (() -> Void)?

    init(id: Int) {
        self.id = id
    }

    static func failed(_ error: CastError) -> CastRequest {
        let request = CastRequest(id: 0)
        request.error = error
        request.isFinished = true
        return request
    }

    /// Stops waiting. `onComplete` is never called after this.
    public func cancel() {
        guard !isFinished else { return }

        isFinished = true
        onComplete = nil
        onReply = nil
        timer?.cancel()
        onCancel?()
        onCancel = nil
    }

    func reply(_ data: Data) {
        guard !isFinished else { return }

        onReply?(data)
        finish(nil)
    }

    func finish(_ error: CastError?) {
        guard !isFinished else { return }

        isFinished = true
        self.error = error
        timer?.cancel()
        onCancel = nil
        onReply = nil
        let onComplete = onComplete
        self.onComplete = nil
        onComplete?(error)
    }
}
