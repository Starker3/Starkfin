//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import SwiftUI

/// The overlay's progress bar (spec 5.5): an accent bar with elapsed time on the left and time left
/// on the right.
///
/// Scrubbing is upstream's: the same `SliderContainer` binding to `ViewState.scrubbedSeconds`,
/// `beginScrub()` on edit, and upstream's press handling commits or cancels. The trickplay preview
/// and chapter gaps are kept. Outside a scrub the bar follows `StarkfinPlaybackClock` (≤ 2 Hz).
struct StarkfinPlaybackProgress: View {

    private typealias ViewState = VideoPlayer.ViewState

    @Default(.VideoPlayer.Overlay.chapterSlider)
    private var chapterSlider

    @Environment(ViewState.self)
    private var viewState
    @Environment(MediaSession.self)
    private var mediaSession

    @EnvironmentObject
    private var focusCoordinator: FocusCoordinator

    @State
    private var clock = StarkfinPlaybackClock()
    @State
    private var sliderSize: CGSize = .zero

    private let previewImageHeight: CGFloat = 200
    private let knobSize: CGFloat = 30

    /// The scrub position while scrubbing, otherwise the sampled playback position.
    private var position: Duration {
        viewState.isScrubbing ? viewState.scrubbedSeconds : clock.seconds
    }

    private var isSampling: Bool {
        PlayerChrome.visibility(for: viewState).showsProgress
    }

    private var runtime: Duration? {
        guard let runtime = mediaSession.item.runtime, runtime > .zero else { return nil }

        return runtime
    }

    private var progress: Double {
        guard let runtime else { return 0 }

        let value = position / runtime
        return value.isFinite ? clamp(value, min: 0, max: 1) : 0
    }

    /// Where the scrub started, so the bar can show the jump (upstream's origin tick).
    private var originPercent: Double? {
        guard viewState.isScrubbing, let runtime, let origin = viewState.scrubOriginSeconds else { return nil }

        let value = (origin / runtime) * 100
        return value.isFinite ? clamp(value, min: 0, max: 100) : nil
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: { progress * 100 },
            set: { percent in
                guard percent.isFinite, let runtime else { return }

                viewState.scrubbedSeconds = runtime * (clamp(percent, min: 0, max: 100) / 100)
            }
        )
    }

    private var slider: some View {
        SliderContainer(
            value: sliderValue,
            total: 100,
            isScrollingEnabled: mediaSession.playbackRequestStatus == .paused && mediaSession.canSeek,
            originProgress: originPercent
        )
        .onEditingChanged { isEditing in
            if isEditing {
                viewState.beginScrub()
            }
        }
        .sliderContainerStyle(StarkfinProgressSliderStyle(playedColor: mediaSession.canSeek ? StarkfinTheme.accent : StarkfinTheme.dimText))
        .if(chapterSlider) { view in
            if let chapters = mediaSession.item.chapters, chapters.isNotEmpty {
                view.inverseMask {
                    VideoPlayer.PlaybackControls.PlaybackProgress.ChapterTrackMask(
                        chapters: chapters,
                        runtime: mediaSession.item.runtime ?? .zero
                    )
                }
            } else {
                view
            }
        }
        // A fixed slot at the focused height, so focusing the bar doesn't move the labels.
        .frame(height: StarkfinProgressSliderStyle.focusedHeight)
        .trackingSize($sliderSize)
        // Outside the chapter mask, so the knob isn't cut to the track's height.
        .overlay(alignment: .leading) {
            scrubKnob
        }
        // Not disabled while it can't seek (upstream's is): opening the overlay always focuses the bar, so a
        // second tap pauses. A disabled bar right after playback starts sent that focus to the Next button.
        // `isScrollingEnabled` already stops a scrub until the item can seek.
    }

    private var timeLabels: some View {
        let seconds = position.seconds

        return HStack(spacing: 12) {
            if mediaSession.activity == .loading || mediaSession.playbackState.isBuffering {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 28, height: 28)
            } else if mediaSession.playbackRequestStatus == .paused {
                Image(systemName: "pause.fill")
                    .font(.caption)
            }

            Text(PlaybackTimeFormatter.elapsed(position: seconds))

            Spacer()

            if let remaining = PlaybackTimeFormatter.remaining(position: seconds, runtime: runtime?.seconds) {
                Text(remaining)
            }

            // When it would finish from here (NER-808); while scrubbing, from the scrub position.
            if let endsAt = EndsAtFormatter.label(
                now: .now,
                runtimeTicks: runtime.map { Int($0.seconds * 10_000_000) },
                playbackPositionTicks: Int(seconds * 10_000_000)
            ) {
                Text("· \(endsAt)")
            }
        }
        .font(.caption)
        .fontWeight(.medium)
        .monospacedDigit()
        .foregroundStyle(focusCoordinator.focusedIDs.contains(ViewState.Focus.progress) ? Color.white : StarkfinTheme.text)
    }

    private var liveIndicator: some View {
        Text(L10n.live)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(StarkfinTheme.accent, in: Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Where the scrub would jump to: a white knob, unlike the accent bar that ends at the current position.
    @ViewBuilder
    private var scrubKnob: some View {
        if viewState.isScrubbing, sliderSize.width > 0 {
            Circle()
                .fill(Color.white)
                .overlay {
                    Circle()
                        .strokeBorder(Color.black.opacity(0.35), lineWidth: 2)
                }
                .frame(width: knobSize, height: knobSize)
                .offset(x: clamp(sliderSize.width * progress - knobSize / 2, min: -knobSize / 2, max: sliderSize.width - knobSize / 2))
        }
    }

    // MARK: - Trickplay preview (upstream's geometry)

    private var videoAspectRatio: CGFloat {
        guard let aspectRatio = (mediaSession.player as? any VideoMediaPlayer)?.videoState.videoSize.aspectRatio else {
            return 1.77
        }

        return clamp(aspectRatio, min: 0.25, max: 4)
    }

    private var previewXOffset: CGFloat {
        guard sliderSize.width.isFinite, sliderSize.width > 0 else { return 0 }

        let previewWidth = previewImageHeight * videoAspectRatio
        let x = sliderSize.width * progress - previewWidth / 2

        return clamp(x, min: 0, max: max(0, sliderSize.width - previewWidth))
    }

    @ViewBuilder
    private var previewImage: some View {
        if viewState.isScrubbing, let provider = mediaSession.playbackItem?.previewImageProvider {
            VideoPlayer.PlaybackControls.PreviewImageView(previewImageProvider: provider)
                .aspectRatio(videoAspectRatio, contentMode: .fit)
                .frame(height: previewImageHeight)
                .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius)
                        .strokeBorder(StarkfinTheme.border, lineWidth: 1)
                }
                .offset(x: previewXOffset, y: -(previewImageHeight + 10))
                .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if mediaSession.item.isLiveStream {
                liveIndicator
            } else {
                slider
                timeLabels
            }
        }
        .coordinatedFocus(ViewState.Focus.progress)
        .overlay(alignment: .topLeading) {
            previewImage
        }
        .onChange(of: isSampling, initial: true) { _, sampling in
            // The overlay hides by opacity only, so sample just while the bar is shown.
            if sampling {
                clock.attach(to: mediaSession)
            } else {
                clock.detach()
            }
        }
        .onAppear {
            // Symmetric with `onDisappear`: a reappearing view that is still sampling re-attaches.
            if isSampling {
                clock.attach(to: mediaSession)
            }
        }
        .onDisappear {
            clock.detach()
        }
        .onChange(of: mediaSession.playbackItem.map(ObjectIdentifier.init)) {
            // A new item starts at a new position; refresh the labels at once.
            clock.sample()
        }
        .onChange(of: viewState.isScrubbing) {
            // Show the committed position at once instead of waiting for the next sample.
            clock.sample()
        }
    }
}

/// The progress track (walkthrough fix): a 10 pt rounded bar, white at 30% with the played part in
/// the accent colour; 14 pt while focused or scrubbing. While scrubbing, the accent still ends at the
/// current position, the stretch to the scrub position is bright white, and `StarkfinPlaybackProgress`
/// draws a white knob at the scrub position. Plain fills, no blur or shadow (A10X).
struct StarkfinProgressSliderStyle: SliderContainerStyle {

    static let height: CGFloat = 10
    static let focusedHeight: CGFloat = 14

    let playedColor: Color

    func makeBody(configuration: SliderContainerStyleConfiguration) -> some View {
        let progress = configuration.progress
        let origin = configuration.originProgress
        // While scrubbing, the played part stays at the current position (where the scrub began).
        let played = origin ?? progress
        let stretchStart = origin.map { min($0, progress) }
        let stretchEnd = origin.map { max($0, progress) }
        let isLarge = configuration.isFocused || configuration.isEditing

        GeometryReader { proxy in
            let width = proxy.size.width

            ZStack(alignment: .leading) {
                Color.white.opacity(0.3)

                playedColor
                    .frame(width: width * played)

                if let stretchStart, let stretchEnd, stretchEnd > stretchStart {
                    Color.white
                        .opacity(0.8)
                        .frame(width: width * (stretchEnd - stretchStart))
                        .offset(x: width * stretchStart)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: isLarge ? Self.focusedHeight : Self.height)
        .frame(maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.2), value: isLarge)
    }
}
