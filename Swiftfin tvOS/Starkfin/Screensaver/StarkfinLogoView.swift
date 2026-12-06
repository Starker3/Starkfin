//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import AVFoundation
import Combine
import SwiftUI

/// Plays the Top Shelf animation once, and tells the view what to do (NER-933). It watches the player
/// through KVO publishers and notifications, with `Task.sleep` for the waits: no polling.
@MainActor
@Observable
final class StarkfinLogoPlayer {

    static let fade: TimeInterval = 1
    private static let startTimeout: TimeInterval = 5
    private static let pause: TimeInterval = 30

    /// The video layer is showing (fading in or in).
    private(set) var isVideoShown = false
    /// Bumps each time the still's drift should restart from the centre.
    private(set) var driftRun = 0
    /// The still drifts (false while the video covers it).
    private(set) var isDrifting = false

    @ObservationIgnored
    private(set) var player: AVPlayer?
    @ObservationIgnored
    private var cancellables: Set<AnyCancellable> = []
    @ObservationIgnored
    private var task: Task<Void, Never>?
    @ObservationIgnored
    private var settleTask: Task<Void, Never>?
    @ObservationIgnored
    private var timeoutTask: Task<Void, Never>?

    private let loop: ScreensaverLoop
    private let motion: Bool
    private var isStopped = false
    /// Hand over after: the animation in progress finishes, then the still holds.
    private var isHandedOver = false

    init(loop: ScreensaverLoop, motion: Bool) {
        self.loop = loop
        self.motion = motion
    }

    func start(holdStill: Bool) {
        restartDrift()
        guard !holdStill,
              let url = Bundle.main.url(forResource: "starkfin-topshelf", withExtension: "mp4")
        else { return }

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .pause
        player.preventsDisplaySleepDuringVideoPlayback = false
        self.player = player

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                if status == .playing {
                    self?.didStartPlaying()
                }
            }
            .store(in: &cancellables)

        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                if status == .failed {
                    self?.holdStill()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.didEnd() }
            .store(in: &cancellables)
        NotificationCenter.default
            .publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.holdStill() }
            .store(in: &cancellables)

        play()
    }

    func stop() {
        isStopped = true
        task?.cancel()
        settleTask?.cancel()
        timeoutTask?.cancel()
        cancellables.removeAll()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func play() {
        guard !isStopped, let player else { return }

        player.seek(to: .zero)
        player.play()
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.startTimeout))
            guard !Task.isCancelled else { return }

            self?.holdStill()
        }
    }

    private func didStartPlaying() {
        guard !isStopped, !isVideoShown else { return }

        timeoutTask?.cancel()
        isVideoShown = true
        // The still stops drifting only once the video fully covers it, so it doesn't snap back in view.
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.fade))
            guard !Task.isCancelled else { return }

            self?.isDrifting = false
        }
    }

    /// Hand over after: no more plays. One in progress finishes first, so the logo doesn't cut off mid-animation.
    func handOver() {
        isHandedOver = true
        if !isVideoShown {
            holdStill()
        }
    }

    private func didEnd() {
        guard !isStopped else { return }

        settleTask?.cancel()
        isVideoShown = false
        restartDrift()
        task?.cancel()
        guard !isHandedOver else {
            player?.pause()
            return
        }

        task = Task { [weak self, loop] in
            try? await Task.sleep(for: .seconds(loop == .continuous ? Self.fade : Self.pause))
            guard !Task.isCancelled else { return }

            self?.play()
        }
    }

    /// The video can't play: keep the still, drifting.
    private func holdStill() {
        guard !isStopped else { return }

        timeoutTask?.cancel()
        settleTask?.cancel()
        task?.cancel()
        isVideoShown = false
        player?.pause()
        if !isDrifting {
            restartDrift()
        }
    }

    private func restartDrift() {
        driftRun += 1
        isDrifting = motion
    }
}

/// The Starkfin logo mode (NER-933): the Top Shelf still, with its video fading in over it.
struct StarkfinLogoView: View {

    let context: StarkfinScreensaverModeContext

    @State
    private var logo: StarkfinLogoPlayer

    init(context: StarkfinScreensaverModeContext) {
        self.context = context
        _logo = State(initialValue: StarkfinLogoPlayer(loop: context.loop, motion: context.motion))
    }

    var body: some View {
        ZStack {
            StarkfinLogoStill(run: logo.driftRun, isDrifting: logo.isDrifting)

            if let player = logo.player {
                StarkfinPlayerLayer(player: player)
                    .opacity(logo.isVideoShown ? 1 : 0)
                    .animation(.linear(duration: StarkfinLogoPlayer.fade), value: logo.isVideoShown)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            logo.start(holdStill: context.isOverPausedPlayer || context.isHandedOver)
        }
        .onChange(of: context.isHandedOver) { _, isHandedOver in
            if isHandedOver {
                logo.handOver()
            }
        }
        .onDisappear {
            logo.stop()
        }
    }
}

/// The still, filling the screen, with the slow zoom and drift toward a random corner.
private struct StarkfinLogoStill: View {

    let run: Int
    let isDrifting: Bool

    @State
    private var isMoving = false
    @State
    private var anchor = UnitPoint.center

    private static let image = UIImage(named: "starkfin-topshelf-still") ?? Bundle.main
        .path(forResource: "starkfin-topshelf-still", ofType: "jpg")
        .flatMap { UIImage(contentsOfFile: $0) }

    var body: some View {
        GeometryReader { proxy in
            if let image = Self.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .scaleEffect(isMoving ? 1.08 : 1, anchor: anchor)
            }
        }
        .background(Color.black)
        .onChange(of: run, initial: true) {
            // Back to the centre without animation, then drift again.
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                isMoving = false
                anchor = UnitPoint(x: Bool.random() ? 0.125 : 0.875, y: Bool.random() ? 0.125 : 0.875)
            }
            guard isDrifting else { return }

            DispatchQueue.main.async {
                withAnimation(.linear(duration: 30)) {
                    isMoving = true
                }
            }
        }
        .onChange(of: isDrifting) {
            // Hidden under the video: reset quietly.
            guard !isDrifting else { return }

            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                isMoving = false
            }
        }
    }
}

private struct StarkfinPlayerLayer: UIViewRepresentable {

    let player: AVPlayer

    func makeUIView(context: Context) -> StarkfinPlayerLayerView {
        let view = StarkfinPlayerLayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: StarkfinPlayerLayerView, context: Context) {
        uiView.playerLayer.player = player
    }
}

private final class StarkfinPlayerLayerView: UIView {

    override static var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}
