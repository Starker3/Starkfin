//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What a session tells the app about its life, in the order Google's SDK told it (spec, "Session").
@MainActor
public protocol CastSessionDelegate: AnyObject {

    func castSessionDidStart(_ session: CastSession)
    func castSession(_ session: CastSession, didFailToStartWith error: CastError)
    /// The connection dropped, or the app went to the background. The receiver keeps playing.
    func castSessionDidSuspend(_ session: CastSession)
    func castSessionDidResume(_ session: CastSession)
    func castSessionWillEnd(_ session: CastSession)
    /// `error` is `nil` when this phone ended the session or the receiver app stopped (another phone took over, or
    /// someone pressed stop on the TV); `.connectionLost` when a reconnect ran out of time.
    func castSession(_ session: CastSession, didEndWith error: CastError?)
}

@MainActor
public protocol CastMediaListener: AnyObject {

    func castSession(_ session: CastSession, didUpdate mediaStatus: CastMediaStatus?)
}

/// One connection to one Chromecast, running Google's Default Media Receiver.
@MainActor
public final class CastSession {

    public enum State: Equatable, Sendable {
        case idle
        case connecting
        case connected
        /// Dropped or backgrounded; reconnecting unless backgrounded.
        case suspended
        case ended
    }

    public static let defaultMediaReceiverAppID = "CC1AD845"
    static let requestTimeout: Duration = .seconds(10)
    /// Longer than the app's 30 s load safeguard, because the receiver answers LOAD only once the media has loaded.
    static let loadTimeout: Duration = .seconds(35)
    /// A receiver that was asleep can take longer than `requestTimeout` to start the app.
    static let launchTimeout: Duration = .seconds(30)
    static let reconnectWindow: Duration = .seconds(15)
    /// Waits between reconnect tries; the last one repeats until the window ends.
    static let reconnectDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]

    public let device: CastDevice
    public private(set) var state: State = .idle
    public weak var delegate: CastSessionDelegate?
    public weak var mediaListener: CastMediaListener?
    public internal(set) var mediaStatus: CastMediaStatus?

    let scheduler: CastScheduler
    var statusReceivedAt: Duration = .zero
    private(set) var application: CastReceiverStatusMessage.Joined?

    private let makeTransport: @MainActor () -> CastTransport
    private let senderID: String
    private var channel: CastChannel?
    private var isChannelConnected = false
    private var nextRequestID = 1
    private var pending: [Int: CastRequest] = [:]
    private var reconnectTimer: CastTimer?
    private var reconnectDeadline: CastTimer?
    private var reconnectEndsAt: Duration?
    private var reconnectAttempts = 0
    private var isBackgrounded = false

    public init(
        device: CastDevice,
        makeTransport: @escaping @MainActor () -> CastTransport,
        scheduler: CastScheduler,
        senderID: String = "sender-\(UUID().uuidString.prefix(8).lowercased())"
    ) {
        self.device = device
        self.makeTransport = makeTransport
        self.scheduler = scheduler
        self.senderID = senderID
    }

    public convenience init(device: CastDevice) {
        self.init(
            device: device,
            makeTransport: { NetworkCastTransport(endpoint: device.endpoint) },
            scheduler: MainCastScheduler.shared
        )
    }

    // MARK: - Life

    public func start() {
        guard state == .idle else { return }

        state = .connecting
        openChannel()
    }

    /// Ends the session. With `stopReceiver`, the receiver app (and so its media) stops too.
    public func end(stopReceiver: Bool) {
        switch state {
        case .idle:
            state = .ended
            return

        case .ended:
            return

        case .connecting, .connected, .suspended:
            break
        }

        delegate?.castSessionWillEnd(self)

        if stopReceiver, isChannelConnected, let application {
            channel?.send(
                CastReceiverRequest(type: "STOP", requestId: takeRequestID(), sessionId: application.sessionId),
                namespace: CastNamespace.receiver,
                to: CastChannel.platformReceiverID
            )
        }

        finish(error: nil, sendingClose: true)
    }

    /// iOS stops sockets in the background: close the connection and leave the receiver playing.
    public func suspendForBackground() {
        guard state == .connected || state == .suspended, !isBackgrounded else { return }

        isBackgrounded = true
        stopReconnecting()

        // Report the suspension before the waiting requests fail, so the app sees why they failed.
        if state == .connected {
            state = .suspended
            delegate?.castSessionDidSuspend(self)
        }
        closeChannel(sendingClose: false, failingPendingWith: .connectionLost)
    }

    public func resumeFromBackground() {
        guard isBackgrounded else { return }

        isBackgrounded = false
        guard state == .suspended else { return }

        beginReconnecting(immediately: true)
    }

    // MARK: - Connection

    private func openChannel() {
        channel?.close(disconnecting: [])
        let channel = CastChannel(transport: makeTransport(), scheduler: scheduler, senderID: senderID)
        self.channel = channel
        isChannelConnected = false

        channel.onEvent = { [weak self, weak channel] event in
            guard let self, let channel, channel === self.channel else { return }

            handle(event)
        }
        channel.open()
    }

    private func handle(_ event: CastChannel.Event) {
        switch event {
        case .connected:
            isChannelConnected = true
            requestReceiverStatus()

        case let .message(message):
            handle(message)

        case let .lost(error):
            channelLost(error)
        }
    }

    private func channelLost(_ error: CastError) {
        channel = nil
        isChannelConnected = false

        switch state {
        case .connecting:
            failPending(.connectionLost)
            fail(error)

        case .connected:
            // Report the suspension before the waiting requests fail, so the app sees why they failed.
            state = .suspended
            delegate?.castSessionDidSuspend(self)
            failPending(.connectionLost)
            guard state == .suspended else { return }

            beginReconnecting(immediately: false)

        case .suspended:
            failPending(.connectionLost)
            scheduleReconnectAttempt()

        case .idle, .ended:
            failPending(.connectionLost)
        }
    }

    private func closeChannel(sendingClose: Bool, failingPendingWith error: CastError?) {
        let destinations = sendingClose ? [application?.transportId].compactMap(\.self) : []
        channel?.close(disconnecting: destinations)
        channel = nil
        isChannelConnected = false

        if let error {
            failPending(error)
        } else {
            for request in Array(pending.values) {
                request.cancel()
            }
            pending.removeAll()
        }
    }

    // MARK: - Joining the receiver app

    private func requestReceiverStatus() {
        let request = sendRequest(CastNamespace.receiver, to: CastChannel.platformReceiverID) {
            CastReceiverRequest(type: "GET_STATUS", requestId: $0)
        }
        request.onReply = { [weak self] data in
            self?.receivedStatusWhileJoining(data)
        }
        request.onComplete = { [weak self] error in
            if let error {
                self?.joinFailed(error)
            }
        }
    }

    private func receivedStatusWhileJoining(_ data: Data) {
        if let application = (try? JSONDecoder().decode(CastReceiverStatusMessage.self, from: data))?.defaultMediaReceiver {
            join(application)
        } else if state == .connecting {
            launch()
        } else {
            // Back after a drop, and the receiver app is gone: someone stopped it.
            receiverStopped()
        }
    }

    private func launch() {
        let request = sendRequest(CastNamespace.receiver, to: CastChannel.platformReceiverID, timeout: Self.launchTimeout) {
            CastReceiverRequest(type: "LAUNCH", requestId: $0, appId: Self.defaultMediaReceiverAppID)
        }
        request.onReply = { [weak self] data in
            if let application = (try? JSONDecoder().decode(CastReceiverStatusMessage.self, from: data))?.defaultMediaReceiver {
                self?.join(application)
            } else {
                self?.joinFailed(.launchFailed)
            }
        }
        request.onComplete = { [weak self] error in
            if let error {
                self?.joinFailed(error)
            }
        }
    }

    private func join(_ application: CastReceiverStatusMessage.Joined) {
        let previousSessionID = self.application?.sessionId
        self.application = application
        channel?.connect(to: application.transportId)

        switch state {
        case .connecting:
            state = .connected
            delegate?.castSessionDidStart(self)

        case .suspended:
            stopReconnecting()
            // A rejoin into a different receiver app: the media under the old status isn't ours any more.
            if previousSessionID != application.sessionId {
                mediaStatus = nil
            }
            state = .connected
            delegate?.castSessionDidResume(self)

        case .idle, .connected, .ended:
            break
        }
    }

    private func joinFailed(_ error: CastError) {
        // The channel already dropped: channelLost handles this try.
        guard channel != nil else { return }

        switch state {
        case .connecting:
            fail(error)

        case .suspended:
            // This reconnect try failed; the next one starts afresh.
            closeChannel(sendingClose: false, failingPendingWith: .connectionLost)
            scheduleReconnectAttempt()

        case .idle, .connected, .ended:
            break
        }
    }

    private func fail(_ error: CastError) {
        closeChannel(sendingClose: false, failingPendingWith: nil)
        state = .ended
        delegate?.castSession(self, didFailToStartWith: error)
    }

    private func receiverStopped() {
        guard state == .connected || state == .suspended else { return }

        delegate?.castSessionWillEnd(self)
        finish(error: nil, sendingClose: false)
    }

    private func finish(error: CastError?, sendingClose: Bool) {
        stopReconnecting()
        closeChannel(sendingClose: sendingClose, failingPendingWith: nil)
        application = nil
        mediaStatus = nil
        state = .ended
        delegate?.castSession(self, didEndWith: error)
    }

    // MARK: - Reconnecting

    private func beginReconnecting(immediately: Bool) {
        reconnectAttempts = 0
        reconnectEndsAt = scheduler.now + Self.reconnectWindow
        reconnectDeadline = scheduler.schedule(after: Self.reconnectWindow) { [weak self] in
            self?.reconnectTimedOut()
        }

        if immediately {
            attemptReconnect()
        } else {
            scheduleReconnectAttempt()
        }
    }

    private func scheduleReconnectAttempt() {
        guard state == .suspended, !isBackgrounded, let reconnectEndsAt else { return }

        let delay = Self.reconnectDelays[min(reconnectAttempts, Self.reconnectDelays.count - 1)]
        reconnectAttempts += 1

        // A try that couldn't start before the window ends is left to the deadline.
        guard scheduler.now + delay < reconnectEndsAt else { return }

        reconnectTimer?.cancel()
        reconnectTimer = scheduler.schedule(after: delay) { [weak self] in
            self?.attemptReconnect()
        }
    }

    private func attemptReconnect() {
        guard state == .suspended, !isBackgrounded else { return }

        openChannel()
    }

    private func reconnectTimedOut() {
        guard state == .suspended else { return }

        delegate?.castSessionWillEnd(self)
        finish(error: .connectionLost, sendingClose: false)
    }

    private func stopReconnecting() {
        reconnectTimer?.cancel()
        reconnectDeadline?.cancel()
        reconnectTimer = nil
        reconnectDeadline = nil
        reconnectEndsAt = nil
    }

    // MARK: - Messages and requests

    private func handle(_ message: CastMessage) {
        guard case let .string(text) = message.payload else { return }

        let data = Data(text.utf8)
        guard let header = try? JSONDecoder().decode(CastHeader.self, from: data) else { return }

        switch message.namespace {
        case CastNamespace.connection:
            if header.type == "CLOSE", message.sourceID == application?.transportId {
                receiverStopped()
            }

        case CastNamespace.receiver:
            handleReceiver(header, data)

        case CastNamespace.media:
            guard message.sourceID == application?.transportId else { return }

            handleMedia(header, data)

        default:
            break
        }
    }

    private func handleReceiver(_ header: CastHeader, _ data: Data) {
        if let id = header.requestId, let request = takePending(id) {
            if header.type == "RECEIVER_STATUS" {
                request.reply(data)
            } else {
                request.finish(.requestFailed(header.type))
            }
            return
        }

        guard header.type == "RECEIVER_STATUS", state == .connected, let application,
              let message = try? JSONDecoder().decode(CastReceiverStatusMessage.self, from: data) else { return }

        // Entries without a sessionId (other apps) can't be ours.
        if !(message.status.applications ?? []).contains(where: { $0.sessionId == application.sessionId }) {
            receiverStopped()
        }
    }

    func sendRequest(
        _ namespace: String,
        to destination: String,
        timeout: Duration = CastSession.requestTimeout,
        _ makePayload: (Int) -> some Encodable
    ) -> CastRequest {
        guard let channel, isChannelConnected else { return .failed(.notConnected) }

        let id = takeRequestID()
        let request = CastRequest(id: id)
        pending[id] = request
        request.onCancel = { [weak self] in
            self?.pending[id] = nil
        }
        request.timer = scheduler.schedule(after: timeout) { [weak self] in
            // The waiting list holds the only reference to a request the caller didn't keep.
            self?.takePending(id)?.finish(.timedOut)
        }

        channel.send(makePayload(id), namespace: namespace, to: destination)
        return request
    }

    /// The waiting request with this `requestId`, removed from the waiting list. `0` is a broadcast, never a reply.
    func takePending(_ id: Int) -> CastRequest? {
        guard id > 0 else { return nil }

        return pending.removeValue(forKey: id)
    }

    private func failPending(_ error: CastError) {
        let requests = Array(pending.values)
        pending.removeAll()
        for request in requests {
            request.finish(error)
        }
    }

    private func takeRequestID() -> Int {
        defer { nextRequestID += 1 }
        return nextRequestID
    }
}
