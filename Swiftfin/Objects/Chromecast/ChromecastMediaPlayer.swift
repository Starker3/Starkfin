//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)
import Foundation
import Observation
import StarkfinCast

// Starkfin: upstream's Chromecast player, moved from Google's Cast SDK to our own StarkfinCast sender (NER-1073).
// The logic is upstream's; only the Cast types changed.
@MainActor
@Observable
final class ChromecastMediaPlayer: MediaPlayer {

    let playbackProfile = PlaybackProfile.chromecast
    let playbackLocation = MediaPlaybackLocation.remote
    let supportedRates = 0.5 ... 2.0
    let session: CastSession
    var displayTitle: String {
        session.device.name
    }

    @ObservationIgnored
    weak var mediaSession: MediaSession?

    private enum Command {
        case load
        case seek(PlaybackTimeline.Seek)
        case transport
        case rate
        case status
        case stopForTransfer
    }

    /// The session while this player has media on it; `nil` before `load` and after `stop`.
    @ObservationIgnored
    private var client: CastSession?
    @ObservationIgnored
    private var commands: [ObjectIdentifier: (request: CastRequest, command: Command)] = [:]
    @ObservationIgnored
    private var progressTask: Task<Void, Never>?
    @ObservationIgnored
    private var loadTimeoutTask: Task<Void, Never>?
    @ObservationIgnored
    private var transferTimeoutTask: Task<Void, Never>?
    @ObservationIgnored
    private var transferContinuation: CheckedContinuation<Void, Error>?
    private var receiverStopped = false
    private var playbackID: String?
    private var isReady = false
    private var loadAcknowledged = false
    private var awaitingStatus = false
    private var isSuspended = false
    private var handledEnd = false

    init(session: CastSession) {
        self.session = session
    }

    isolated deinit {
        stop()
    }

    func load(_ item: MediaPlayerItem) {
        stop()

        guard session.state == .connected else {
            mediaSession?.playerDidFail(ErrorMessage(L10n.castConnectionFailed), from: self)
            return
        }

        let client = session
        self.client = client
        receiverStopped = false
        client.mediaListener = self

        let playbackID = UUID().uuidString
        self.playbackID = playbackID

        let load = CastLoadRequest(
            url: item.url,
            title: item.baseItem.displayTitle,
            isEpisode: item.baseItem.type == .episode,
            isLive: item.baseItem.isLiveStream,
            duration: item.baseItem.runtime?.seconds,
            playbackID: playbackID,
            autoplay: mediaSession?.playbackRequestStatus == .playing,
            startTime: item.baseItem.startSeconds?.seconds ?? 0,
            playbackRate: mediaSession?.effectiveRate ?? 1
        )

        track(client.load(load), as: .load)

        guard self.playbackID == playbackID else { return }

        startLoadTimeout(for: playbackID)

        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                self?.publishPosition()
                if self?.client?.mediaStatus?.playerState == .idle {
                    self?.update(self?.client?.mediaStatus)
                }
            }
        }
    }

    private func startLoadTimeout(for playbackID: String) {
        loadTimeoutTask?.cancel()
        loadTimeoutTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self, self.playbackID == playbackID, !isReady else { return }

            mediaSession?.playerDidFail(ErrorMessage(L10n.castConnectionFailed), from: self)
        }
    }

    private func owns(_ status: CastMediaStatus?) -> Bool {
        guard let playbackID else { return false }

        return Self.owns(status, playbackID: playbackID)
    }

    private static func owns(_ status: CastMediaStatus?, playbackID: String) -> Bool {
        status?.playbackID == playbackID
    }

    private var canSendCommands: Bool {
        !isSuspended && !awaitingStatus && client?.state == .connected && owns(client?.mediaStatus)
    }

    func play() {
        guard canSendCommands, let client else { return }

        track(client.play(), as: .transport)
    }

    func pause() {
        guard canSendCommands, let client else { return }

        track(client.pause(), as: .transport)
    }

    func setRate(_ rate: Double) {
        guard isReady, canSendCommands, let client else { return }

        track(client.setPlaybackRate(min(max(rate, supportedRates.lowerBound), supportedRates.upperBound)), as: .rate)
    }

    func stop() {
        let shouldStop = !receiverStopped && owns(client?.mediaStatus)
        let pendingLoadID = !receiverStopped && !isReady ? playbackID : nil
        let continuation = transferContinuation

        transferContinuation = nil
        transferTimeoutTask?.cancel()
        transferTimeoutTask = nil

        let previousClient = client

        if client?.mediaListener === self {
            client?.mediaListener = nil
        }
        client = nil
        playbackID = nil
        isReady = false
        loadAcknowledged = false
        awaitingStatus = false
        isSuspended = false
        handledEnd = false
        progressTask?.cancel()
        progressTask = nil
        loadTimeoutTask?.cancel()
        loadTimeoutTask = nil

        let requests = commands.values.map(\.request)
        commands.removeAll()

        for request in requests {
            request.cancel()
        }

        if shouldStop, previousClient?.state == .connected {
            _ = previousClient?.stopMedia()
        } else if let pendingLoadID, let previousClient {
            Self.stopPendingLoad(pendingLoadID, on: previousClient)
        }

        continuation?.resume(throwing: CancellationError())
    }

    /// An in-flight LOAD can outlive dismissal. Retain only its session and identifier
    /// until it appears, so cleanup never sends STOP against another sender's media.
    private static func stopPendingLoad(_ playbackID: String, on client: CastSession) {
        Task {
            let deadline = ContinuousClock.now.advanced(by: .seconds(30))

            while ContinuousClock.now < deadline {
                if client.state == .connected, owns(client.mediaStatus, playbackID: playbackID) {
                    _ = client.stopMedia()
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stopForTransfer() async throws {
        guard playbackID != nil, !receiverStopped else {
            stop()
            return
        }
        guard let client, client.state == .connected else {
            stop()
            throw ErrorMessage(L10n.castConnectionFailed)
        }
        guard owns(client.mediaStatus) || !isReady else {
            stop()
            return
        }

        try await withTaskCancellationHandler {
            try Task.checkCancellation()

            try await withCheckedThrowingContinuation { continuation in
                transferContinuation = continuation
                transferTimeoutTask = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }

                    self?.finishTransfer(error: ErrorMessage(L10n.unableToStopRemotePlayback))
                }

                stopOwnedMediaForTransfer()
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finishTransfer(error: CancellationError()) }
        }
    }

    private func stopOwnedMediaForTransfer() {
        guard transferContinuation != nil, let client, owns(client.mediaStatus),
              !commands.values.contains(where: {
                  if case .stopForTransfer = $0.command {
                      true
                  } else {
                      false
                  }
              }) else { return }

        track(client.stopMedia(), as: .stopForTransfer)
    }

    private func finishTransfer(error: Error?) {
        guard let continuation = transferContinuation else { return }

        transferContinuation = nil
        receiverStopped = receiverStopped || error == nil
        stop()

        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    func sessionEnded(receiverStopped: Bool) {
        self.receiverStopped = receiverStopped
    }

    func seek(_ request: PlaybackTimeline.Seek) {
        guard isReady, canSendCommands, let client else {
            mediaSession?.playerDidCompleteSeek(request, position: nil, from: self)
            return
        }

        track(client.seek(to: request.target.seconds), as: .seek(request))
    }

    func cancelSeek() {
        let seeks = commands.filter {
            if case .seek = $0.value.command {
                true
            } else {
                false
            }
        }

        for (key, pending) in seeks {
            commands.removeValue(forKey: key)
            pending.request.cancel()
        }
    }

    func connectionSuspended() {
        publishPosition()
        isSuspended = true
        // Starkfin: the load timeout mustn't fire while the phone is away; the resume's status restarts it.
        if !isReady {
            loadTimeoutTask?.cancel()
            loadTimeoutTask = nil
        }
        cancelSeek()
        mediaSession?.playerDidUpdate(PlaybackState(isBuffering: true), from: self)
    }

    func connectionResumed() {
        if client?.mediaListener === self {
            client?.mediaListener = nil
        }
        client = session
        session.mediaListener = self
        isSuspended = false
        awaitingStatus = true

        // Status, rather than another LOAD, determines where the receiver continued playing.
        track(session.requestStatus(), as: .status)
    }

    private func track(_ request: CastRequest, as command: Command) {
        if let error = request.error {
            // Couldn't be sent at all: fail it the way a sent request fails.
            commands[ObjectIdentifier(request)] = (request, command)
            failed(request, error: error)
            return
        }

        commands[ObjectIdentifier(request)] = (request, command)
        request.onComplete = { [weak self, weak request] error in
            guard let self, let request else { return }

            if let error {
                failed(request, error: error)
            } else {
                requestDidComplete(request)
            }
        }
    }

    private func publishPosition() {
        guard isReady, canSendCommands, let position = client?.approximateStreamPosition(), position.isFinite else { return }

        mediaSession?.playerDidUpdatePosition(.seconds(position), from: self)
    }

    private func update(_ status: CastMediaStatus?) {
        guard !isSuspended, !awaitingStatus, let status, let mediaSession, mediaSession.player === self else { return }
        guard owns(status) else {
            // Another sender replaced our media. Do not stop or take control of its session.
            if isReady {
                mediaSession.setPlaybackRequestStatus(status: .paused)
                mediaSession.returnToLocalPlayback()
            }
            return
        }

        let wasReady = isReady
        let isActive = status.playerState == .playing || status.playerState == .paused || status.playerState == .buffering
        if isActive, loadAcknowledged {
            isReady = true
            loadTimeoutTask?.cancel()
            loadTimeoutTask = nil
        }

        mediaSession.playerDidUpdate(
            PlaybackState(
                isReady: isReady,
                isPlaying: status.playerState == .playing,
                isSeekable: status.supportsSeek,
                duration: status.duration.map { .seconds($0) },
                isBuffering: status.playerState == .buffering || status.playerState == .loading
            ),
            from: self
        )

        publishPosition()

        guard mediaSession.player === self else { return }

        if !wasReady, isReady {
            // Pause/play may have changed while the receiver was loading.
            if mediaSession.playbackRequestStatus == .paused, status.playerState != .paused {
                pause()
            }

            if mediaSession.playbackRequestStatus == .playing, status.playerState == .paused {
                play()
            }

            setRate(mediaSession.effectiveRate)
        } else if !commands.values.contains(where: {
            if case .transport = $0.command {
                true
            } else {
                false
            }
        }) {
            if status.playerState == .playing {
                mediaSession.playerDidRequestPlayback(.playing, from: self)
            }

            if status.playerState == .paused {
                mediaSession.playerDidRequestPlayback(.paused, from: self)
            }
        }
        guard status.playerState == .idle, !handledEnd else { return }

        handledEnd = true

        switch status.idleReason {
        case .finished:
            // A seek completion may still be pending when the receiver reports idle.
            // Let the next status poll retry the end event after the timeline settles.
            handledEnd = mediaSession.canControlPlayback && !mediaSession.isSeeking
            if handledEnd {
                mediaSession.ended(from: self)
            }

        case .error:
            mediaSession.playerDidFail(ErrorMessage(L10n.remotePlaybackFailed), from: self)

        case .cancelled, .interrupted:
            mediaSession.setPlaybackRequestStatus(status: .paused)
            mediaSession.returnToLocalPlayback()

        case nil:
            handledEnd = false
        }
    }
}

extension ChromecastMediaPlayer: CastMediaListener {

    func castSession(_ session: CastSession, didUpdate mediaStatus: CastMediaStatus?) {
        guard client === session else { return }

        awaitingStatus = false

        if transferContinuation != nil {
            stopOwnedMediaForTransfer()
            return
        }

        update(mediaStatus)
    }

    private func requestDidComplete(_ request: CastRequest) {
        guard let pending = commands.removeValue(forKey: ObjectIdentifier(request)) else { return }

        switch pending.command {
        case .stopForTransfer:
            finishTransfer(error: nil)
            return

        case let .seek(seek):
            // Use the receiver's landing position, never assume it accepted the exact target.
            let position = owns(client?.mediaStatus) ? client?.mediaStatus?.currentTime : nil
            mediaSession?.playerDidCompleteSeek(seek, position: position.flatMap { $0.isFinite ? .seconds($0) : nil }, from: self)

        case .load:
            loadAcknowledged = true
            stopOwnedMediaForTransfer()

        case .status:
            awaitingStatus = false

            // Starkfin: back after a drop and the receiver has no media of ours (it finished, or another phone
            // replaced it, while we were away): hand back to the phone, as for replaced media, instead of buffering forever.
            // A LOAD still pending at the drop (playbackID set) counts as ours to hand back.
            if isReady || playbackID != nil, !owns(client?.mediaStatus), let mediaSession, mediaSession.player === self {
                mediaSession.setPlaybackRequestStatus(status: .paused)
                mediaSession.returnToLocalPlayback()
                return
            }

            // Starkfin: our media is on the receiver, so a LOAD that was pending at the drop did go through.
            if !isReady, owns(client?.mediaStatus) {
                loadAcknowledged = true
            }

        case .transport, .rate:
            break
        }
        update(client?.mediaStatus)

        // Starkfin: still not playing after the resume: give the receiver another 30 s.
        if case .status = pending.command, !isReady, let playbackID, client != nil {
            startLoadTimeout(for: playbackID)
        }
    }

    private func failed(_ request: CastRequest, error: CastError) {
        guard let pending = commands.removeValue(forKey: ObjectIdentifier(request)) else { return }

        switch pending.command {
        case .stopForTransfer:
            finishTransfer(error: ErrorMessage(L10n.unableToStopRemotePlayback))

        case .load:
            // Starkfin: the connection dropped while the LOAD was pending: its outcome is unknown. The resume's
            // status decides (see `.status`).
            if error == .connectionLost, isSuspended {
                break
            }

            if transferContinuation != nil {
                finishTransfer(error: ErrorMessage(L10n.unableToStopRemotePlayback))
            } else {
                mediaSession?.playerDidFail(ErrorMessage(L10n.remotePlaybackFailed), from: self)
            }

        case let .seek(seek):
            mediaSession?.playerDidCompleteSeek(seek, position: nil, from: self)

        case .transport, .rate:
            mediaSession?.commandError = L10n.remoteCommandFailed
            update(client?.mediaStatus)

        case .status:
            mediaSession?.playerDidFail(ErrorMessage(L10n.castConnectionFailed), from: self)
        }
    }
}
#endif
