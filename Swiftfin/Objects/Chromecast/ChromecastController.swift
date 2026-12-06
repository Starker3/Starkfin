//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)
import Defaults
import Foundation
import Observation
import StarkfinCast
import UIKit

// Starkfin: upstream's Chromecast controller, moved from Google's Cast SDK to our own StarkfinCast sender
// (NER-1073). It plays the role of Google's discovery and session managers.
@MainActor
@Observable
final class ChromecastController: CastSessionDelegate {

    private static var instance: ChromecastController?

    // TODO: use Factory
    static var shared: ChromecastController {
        if let instance {
            return instance
        }

        let controller = ChromecastController()
        instance = controller
        return controller
    }

    private(set) var devices: [CastDevice] = []
    @ObservationIgnored
    private weak var mediaSession: MediaSession?
    @ObservationIgnored
    private let browser = CastBrowser()
    @ObservationIgnored
    private var currentSession: CastSession?
    // Starkfin: the session that dropped or went to the background and hasn't resumed, to pause before handing back.
    @ObservationIgnored
    private weak var suspendedSession: CastSession?

    private init() {
        browser.onChange = { [weak self] devices in
            self?.didUpdateDeviceList(devices)
        }

        // Google's SDK suspended sessions in the background (suspendSessionsWhenBackgrounded); iOS stops the socket
        // there anyway.
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.currentSession?.suspendForBackground()
            }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.currentSession?.resumeFromBackground()
            }
        }
    }

    func startDiscovery() {
        guard Defaults[.Experimental.chromecast] else { return }

        browser.start()
        didUpdateDeviceList(browser.devices)
    }

    func stopDiscovery() {
        browser.stop()
    }

    static func updateAvailability() {
        guard !Defaults[.Experimental.chromecast], let instance else { return }

        instance.browser.stop()
        instance.devices = []

        let mediaSession = instance.mediaSession
        instance.mediaSession = nil

        Task {
            await mediaSession?.returnToLocalPlayback()?.value
            guard !Defaults[.Experimental.chromecast] else { return }

            instance.currentSession?.end(stopReceiver: true)
        }
    }

    private func didUpdateDeviceList(_ devices: [CastDevice]) {
        guard Defaults[.Experimental.chromecast] else { return }

        self.devices = devices
    }

    func select(_ device: CastDevice, for mediaSession: MediaSession) {
        guard Defaults[.Experimental.chromecast], mediaSession.canControlPlayback,
              mediaSession.item.mediaType == .video else { return }

        self.mediaSession = mediaSession

        Task {
            if let current = currentSession, current.device.id == device.id {
                switch current.state {
                case .connected:
                    startPlayback(in: current)
                    return

                case .connecting:
                    // castSessionDidStart starts playback for this media session.
                    return

                case .idle, .suspended, .ended:
                    break
                }
            }

            await mediaSession.returnToLocalPlayback()?.value
            guard Defaults[.Experimental.chromecast], self.mediaSession === mediaSession,
                  mediaSession.canControlPlayback else { return }

            // Google's session manager ended the old session before starting another.
            currentSession?.end(stopReceiver: true)

            let session = CastSession(device: device)
            session.delegate = self
            currentSession = session
            session.start()
        }
    }

    private func startPlayback(in session: CastSession) {
        guard Defaults[.Experimental.chromecast], let mediaSession, mediaSession.canControlPlayback,
              mediaSession.item.mediaType == .video,
              (mediaSession.player as? ChromecastMediaPlayer)?.session !== session else { return }

        mediaSession.transfer(to: ChromecastMediaPlayer(session: session))
    }

    // MARK: - CastSessionDelegate

    func castSessionDidStart(_ session: CastSession) {
        guard session === currentSession else { return }

        startPlayback(in: session)
    }

    func castSessionDidResume(_ session: CastSession) {
        if suspendedSession === session {
            suspendedSession = nil
        }

        guard Defaults[.Experimental.chromecast], let player = mediaSession?.player as? ChromecastMediaPlayer,
              player.session === session else { return }

        player.connectionResumed()
    }

    func castSessionDidSuspend(_ session: CastSession) {
        suspendedSession = session

        guard let player = mediaSession?.player as? ChromecastMediaPlayer, player.session === session else { return }

        player.connectionSuspended()
    }

    func castSessionWillEnd(_ session: CastSession) {
        guard let player = mediaSession?.player as? ChromecastMediaPlayer, player.session === session else { return }

        player.connectionSuspended()
    }

    func castSession(_ session: CastSession, didEndWith error: CastError?) {
        let wasSuspended = suspendedSession === session
        if wasSuspended {
            suspendedSession = nil
        }
        if session === currentSession {
            currentSession = nil
        }

        guard let mediaSession, let player = mediaSession.player as? ChromecastMediaPlayer, player.session === session else { return }

        player.sessionEnded(receiverStopped: error == nil)

        // Starkfin: also when the session ended while suspended (the receiver app was gone on rejoin), so local
        // playback doesn't start aloud after a long lock.
        if error != nil || wasSuspended {
            mediaSession.setPlaybackRequestStatus(status: .paused)
        }

        mediaSession.returnToLocalPlayback()

        if error != nil {
            mediaSession.commandError = L10n.castConnectionFailed
        }
    }

    func castSession(_ session: CastSession, didFailToStartWith error: CastError) {
        if session === currentSession {
            currentSession = nil
        }

        mediaSession?.commandError = L10n.castConnectionFailed
    }
}
#endif
