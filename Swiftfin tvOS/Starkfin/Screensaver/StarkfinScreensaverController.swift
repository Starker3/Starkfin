//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import Defaults
import FactoryKit
import Observation
import SwiftUI
import UIKit

/// Starts the screensaver when Starkfin has been idle for Start after, and closes it on any press (NER-933).
///
/// It owns the idle check (one 5 s loop), the window's idle recogniser, the presentation, and the keep-awake video
/// that holds tvOS's own screensaver off. That plays while Starkfin is idle in front, up to a minute past Start
/// after, so ours starts before Aerials; then while ours shows, until Hand over after. Ours then keeps showing until
/// Aerials takes over, after the Apple TV's own delay, or fades to black if Aerials never comes.
///
/// It never sets `isIdleTimerDisabled`: after an app lets go of it, tvOS skips Aerials until the next press.
@MainActor
final class StarkfinScreensaverController {

    static let shared = StarkfinScreensaverController()

    private static let checkEvery: Duration = .seconds(5)

    private var loop: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []
    private var recognizer: StarkfinIdleRecognizer?
    private var lastInput = Date()

    private var host: StarkfinScreensaverHostingController?
    private var model: StarkfinScreensaverModel?
    private var shownAt: Date?
    /// The Screensaver setting when it was shown, so changing it to Off closes it.
    private var modeAtShow: ScreensaverMode = .off
    /// When Turn off after passed and the keep-awake video stopped.
    private var turnedOffAt: Date?

    private var isShowing: Bool {
        host != nil
    }

    private init() {}

    func start() {
        guard loop == nil else { return }

        StarkfinPhotoSync.shared.start()

        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.checkEvery)
                self?.tick()
            }
        }

        let center = NotificationCenter.default
        center.publisher(for: UIWindow.didBecomeKeyNotification)
            .merge(with: center.publisher(for: UIScene.didActivateNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.installRecognizer() }
            }
            .store(in: &observers)

        Notifications[.didStartPlayback]
            .publisher
            .merge(with: Notifications[.applicationDidEnterBackground].publisher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hide()
                    StarkfinScreensaverKeepAwake.shared.set(false)
                }
            }
            .store(in: &observers)

        // Time spent in other apps, or under Aerials, isn't idle time in Starkfin: coming back counts as input.
        // The press that closed Aerials after Turn off after also closes ours under it.
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }

                    self.lastInput = Date()
                    if self.turnedOffAt != nil {
                        self.hide()
                    }
                }
            }
            .store(in: &observers)

        installRecognizer()

        #if DEBUG
        // `-StarkfinScreensaverPreview <mode>`: show that mode 3 s after launch, for simulator checks.
        // `settings` opens the Screensaver settings page instead, `licences` the Open-source licences page,
        // `profiles` Settings > Profiles.
        if let raw = UserDefaults.standard.string(forKey: "StarkfinScreensaverPreview") {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                // Library items and Continue watching need a profile: wait (up to 2 min) until one is picked.
                if raw == "library" || raw == "continueWatching" {
                    for _ in 0 ..< 120 where Container.shared.userSessionManager().state != .signedIn {
                        try? await Task.sleep(for: .seconds(1))
                    }
                    try? await Task.sleep(for: .seconds(3))
                }
                if raw == "settings" {
                    self?.presentPageForTesting(StarkfinScreensaverSettingsView())
                } else if raw == "licences" {
                    self?.presentPageForTesting(StarkfinLicencesView())
                } else if raw == "profiles" {
                    // Settings > Profiles as Settings shows it, with its PIN prompts, under a Restricted test profile.
                    self?.presentPageForTesting(
                        WithLocalUserAuthentication {
                            Form(image: .formLogo) {
                                StarkfinProfilesSettingsSection()
                            }
                        }
                    )
                } else if raw.hasPrefix("manage-"),
                          let user = StarkfinProfileStore.users.first(where: { $0.username == String(raw.dropFirst(7)) })
                {
                    // `manage-<username>`: that profile's page (Settings > Profiles > it), without signing in.
                    self?.presentPageForTesting(
                        WithLocalUserAuthentication {
                            StarkfinManageProfileView(user: user, onChange: {})
                        }
                    )
                } else if let mode = ScreensaverMode(rawValue: raw) {
                    self?.show(mode: mode)
                }
            }
        }
        #endif
    }

    #if DEBUG
    /// A Settings page on its own (Screensaver, Open-source licences), so it can be checked in the simulator with a
    /// test profile that can't open Settings.
    private func presentPageForTesting(_ view: some View) {
        guard let presenter = topmostController() else { return }

        let page = UIHostingController(rootView: NavigationStack { view })
        page.modalPresentationStyle = .fullScreen
        presenter.present(page, animated: false)
    }
    #endif

    /// Settings > Screensaver > Preview: starts it now. The press that chose Preview began before it
    /// showed, so it doesn't close it.
    func preview() {
        hide()
        DispatchQueue.main.async { [weak self] in
            self?.show()
        }
    }

    // MARK: - Idle

    /// A video plays (a paused one counts as idle).
    var isPlaying: Bool {
        guard let session = Container.shared.mediaPlayerManager().currentSession else { return false }

        return session.hasActivePlayback && session.playbackRequestStatus == .playing
    }

    private func tick() {
        installRecognizer()
        let now = Date()
        let mode = Defaults[.starkfinScreensaverMode]

        // A video that plays is activity: idle time starts when it stops. A paused one counts as idle.
        if isPlaying {
            lastInput = now
        }

        if isShowing {
            // Self-heal: if present() failed silently, stop holding tvOS off.
            if let host, host.presentingViewController == nil, host.transitionCoordinator == nil {
                finishHiding()
                return
            }

            // Until hand-over, hold only while Starkfin is in front: not under Control Center, Siri or the app switcher.
            if turnedOffAt == nil {
                StarkfinScreensaverKeepAwake.shared.set(UIApplication.shared.applicationState == .active)
            }

            if (mode == .off && modeAtShow != .off) || isPlaying {
                hide()
            } else if let turnedOffAt {
                if let model, !model.isTurnedOff,
                   ScreensaverRules.shouldGoDark(turnedOffFor: now.timeIntervalSince(turnedOffAt))
                {
                    model.isTurnedOff = true
                }
            } else if let shownAt,
                      ScreensaverRules.shouldTurnOff(
                          shownFor: now.timeIntervalSince(shownAt),
                          turnOff: Defaults[.starkfinScreensaverTurnOff]
                      )
            {
                turnOff()
            }
            return
        }

        let idleFor = now.timeIntervalSince(lastInput)
        let startAfter = Defaults[.starkfinScreensaverStartAfter]
        // A playing film keeps tvOS awake by itself.
        StarkfinScreensaverKeepAwake.shared.set(
            UIApplication.shared.applicationState == .active && !isPlaying
                && ScreensaverRules.shouldHoldOff(idleFor: idleFor, startAfter: startAfter, mode: mode)
        )

        // Without the recogniser there's no idle time to go on.
        guard recognizer != nil,
              UIApplication.shared.applicationState == .active,
              ScreensaverRules.shouldStart(
                  idleFor: idleFor,
                  startAfter: startAfter,
                  mode: mode,
                  isPlaying: isPlaying,
                  isShowing: false
              )
        else { return }

        show()
    }

    private func installRecognizer() {
        if let window = recognizer?.view as? UIWindow, window.windowScene != nil {
            return
        }
        guard let window = UIApplication.shared.keyWindow else { return }

        if let recognizer {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }
        let recognizer = StarkfinIdleRecognizer { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        window.addGestureRecognizer(recognizer)
        self.recognizer = recognizer
    }

    private func handle(_ event: StarkfinIdleRecognizer.Event) {
        lastInput = Date()

        // A press or touch that began while the screensaver showed closes it once it ends, so the
        // whole press stays inside the screensaver. One that began before it showed is ignored.
        if case let .ended(began) = event, let shownAt, began >= shownAt {
            closeSoon()
        }
    }

    // MARK: - Showing

    private func show(mode override: ScreensaverMode? = nil) {
        guard !isShowing else { return }

        let setting = Defaults[.starkfinScreensaverMode]
        let signedIn = Container.shared.userSessionManager().state == .signedIn
        let chain = ScreensaverRules.fallbackChain(override ?? setting, signedIn: signedIn)
        guard !chain.isEmpty, let presenter = topmostController() else { return }

        let session = Container.shared.mediaPlayerManager().currentSession
        let model = StarkfinScreensaverModel(
            chain: chain,
            showClock: Defaults[.starkfinScreensaverClock],
            showCaptions: Defaults[.starkfinScreensaverCaptions],
            interval: Defaults[.starkfinScreensaverInterval].seconds,
            loop: Defaults[.starkfinScreensaverLoop],
            motion: Dictionary(uniqueKeysWithValues: chain.map { ($0, starkfinScreensaverMotion(for: $0)) }),
            isOverPausedPlayer: session.map { $0.hasActivePlayback && $0.playbackRequestStatus == .paused } ?? false
        )
        let host = StarkfinScreensaverHostingController(
            rootView: StarkfinScreensaverView(model: model) { [weak self] in
                self?.closeSoon()
            }
        )
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .black
        host.onPressEnded = { [weak self] in
            self?.closeSoon()
        }
        host.onDisappear = { [weak self, weak host] in
            guard let self, let host, host === self.host else { return }

            // Dismissed from underneath, e.g. the cover it sat on closed.
            self.finishHiding()
        }

        self.host = host
        self.model = model
        shownAt = Date()
        modeAtShow = setting
        presenter.present(host, animated: true)
        StarkfinScreensaverKeepAwake.shared.set(true)
        // The screensaver starting ends the PIN grace in Settings (owner, 16 Nov).
        StarkfinPinGrace.endAll()
        observePlayback(from: session?.id)
    }

    /// The controller on top of everything: the player and sheets are full-screen covers.
    private func topmostController() -> UIViewController? {
        var controller = UIApplication.shared.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        guard let controller, !controller.isBeingDismissed, !controller.isBeingPresented else { return nil }

        return controller
    }

    /// Turn off after: stop the keep-awake video, so tvOS counts its own delay from now. Ours keeps showing until
    /// Aerials takes over (tvOS backgrounds Starkfin) or a press closes it.
    private func turnOff() {
        turnedOffAt = Date()
        model?.isHandedOver = true
        StarkfinScreensaverKeepAwake.shared.set(false)
    }

    /// Opening the player, or playback starting, closes it.
    private func observePlayback(from sessionID: UUID?) {
        let manager = Container.shared.mediaPlayerManager()
        withObservationTracking {
            _ = manager.currentSession?.playbackRequestStatus
        } onChange: {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    StarkfinScreensaverController.shared.playbackChanged(from: sessionID)
                }
            }
        }
    }

    private func playbackChanged(from sessionID: UUID?) {
        guard isShowing else { return }

        let current = Container.shared.mediaPlayerManager().currentSession
        if let current, current.id != sessionID || isPlaying {
            hide()
        } else {
            observePlayback(from: sessionID)
        }
    }

    // MARK: - Hiding

    /// Closes it on the next turn of the run loop, once the closing press has been delivered to it.
    private func closeSoon() {
        DispatchQueue.main.async { [weak self] in
            self?.hide()
        }
    }

    func hide() {
        guard let host else { return }

        finishHiding()
        if let transition = host.transitionCoordinator {
            // Still fading in: dismiss once the presentation has finished.
            transition.animate(alongsideTransition: nil) { _ in
                host.dismiss(animated: false)
            }
        } else {
            host.dismiss(animated: false)
        }
    }

    private func finishHiding() {
        host = nil
        model = nil
        shownAt = nil
        turnedOffAt = nil
        StarkfinScreensaverKeepAwake.shared.set(false)
        lastInput = Date()
    }
}

/// Hosts the screensaver. It keeps every press to itself, so nothing reaches the screen underneath or
/// exits the app, and reports when a press ends.
final class StarkfinScreensaverHostingController: UIHostingController<StarkfinScreensaverView> {

    var onPressEnded: (() -> Void)?
    var onDisappear: (() -> Void)?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {}

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {}

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        onPressEnded?()
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {}

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        onDisappear?()
    }
}
