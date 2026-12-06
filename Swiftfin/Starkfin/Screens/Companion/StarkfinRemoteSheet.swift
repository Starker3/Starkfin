//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// The remote (iOS part 4 spec §2), for the connected TV, as an inset grouped list (NER-1028): first the artwork and
/// title, a position slider that seeks on release, play/pause, back 10 s, forward 30 s, previous and next, and Stop
/// (`CompanionRemote.buttons`); then the rows the TV takes (`CompanionRemoteList.rows`): Audio, Subtitles, Quality,
/// Volume (a slider between − and +, NER-1033) and Mute. While the Apple TV's slow-line question shows, the title is
/// there paused at its start, and Quality answers the question (NER-1028 R6). It follows the TV about once a second
/// while open (`StarkfinCompanionHost`), and shows the app's toasts over itself (plan ruling P15). The header names the
/// TV and opens the TV list, to switch TV or disconnect (P7).
struct StarkfinRemoteSheet: View {

    @Environment(\.dismiss)
    private var dismiss

    @ScaledMetric(relativeTo: .title)
    private var posterWidth: CGFloat = 120

    /// The position slider's value while it's dragged, in seconds; `nil` while it follows the TV.
    @State
    private var dragSeconds: Double?
    /// The volume slider's value while it's dragged; `nil` while it follows the TV.
    @State
    private var dragVolume: Double?

    let companion: StarkfinCompanionStore

    private var tvName: String {
        companion.link?.name ?? "TV"
    }

    var body: some View {
        StarkfinPageToasts {
            NavigationStack {
                List {
                    if let state = companion.remoteState {
                        Section {
                            controls(state)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))

                        let rows = companion.remoteRows
                        if !rows.isEmpty {
                            Section {
                                ForEach(rows, id: \.self) { row in
                                    listRow(row, state: state)
                                }
                            }
                        }
                    } else {
                        Section {
                            Text(CompanionCopy.nothingPlaying(name: tvName))
                                .font(.body)
                                .foregroundStyle(StarkfinTheme.dimText)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 32)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                // iPad: a readable column rather than the sheet's whole width.
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .starkfinBackground()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        tvHeader
                    }

                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.close) {
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.large])
        // iPad: the page size, as tall as the screen allows. The form size cut the list's first row in half and would
        // have hidden Audio and Subtitles (QA, NER-1028). iPhone's sheet is the same either way.
        .presentationSizing(.page)
        .preferredColorScheme(.dark)
        // The TV went away (the connection ended with its note): nothing is left to control.
        .onChange(of: companion.link == nil) { _, isDisconnected in
            if isDisconnected {
                dismiss()
            }
        }
    }

    /// The TV's name: opens the TV list, to switch TV or disconnect (plan ruling P7).
    private var tvHeader: some View {
        Button {
            companion.sheet = .list
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "tv")
                Text(tvName)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.headline)
            .foregroundStyle(StarkfinTheme.text)
        }
        .accessibilityLabel(Text(verbatim: tvName))
        .accessibilityHint("Shows the TVs you can play on.")
    }

    // MARK: - The controls

    private func controls(_ state: CompanionRemoteState) -> some View {
        VStack(spacing: 24) {
            if let item = companion.connectedSession?.nowPlaying {
                StarkfinCompanionPoster(item: item)
                    .frame(width: posterWidth)
                    .accessibilityHidden(true)
            }

            VStack(spacing: 4) {
                Text(state.title.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.text)
                    .accessibilityAddTraits(.isHeader)

                if let subtitle = state.title.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
            }
            .multilineTextAlignment(.center)

            if state.buttons.contains(.seek), let runtimeTicks = state.runtimeTicks {
                positionSlider(state, runtimeTicks: runtimeTicks)
            }

            endsAt

            transport(state)

            Button {
                companion.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(StarkfinPillButtonStyle())
        }
        .frame(maxWidth: .infinity)
    }

    /// "Ends at 9:42 PM" from the TV's reported position and the title's runtime, as the Apple TV player's (NER-1061).
    /// Each poll of the TV brings new values; the clock moves it on between them, and while paused.
    @ViewBuilder
    private var endsAt: some View {
        if let session = companion.connectedSession {
            // The clock only makes the label refresh while paused; "now" is the real time, not the minute's start,
            // or the end time would slide back within each minute while playing (the position moves on every poll).
            TimelineView(.everyMinute) { _ in
                let dragged = dragSeconds.map { Int($0 * Double(CompanionRemote.ticksPerSecond)) }
                if let label = CompanionRemote.endsAtLabel(for: session, now: .now, draggedToTicks: dragged) {
                    Text(label)
                        .font(.footnote)
                        .foregroundStyle(StarkfinTheme.dimText)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private func positionSlider(_ state: CompanionRemoteState, runtimeTicks: Int) -> some View {
        let ticksPerSecond = Double(CompanionRemote.ticksPerSecond)
        let runtime = Double(runtimeTicks) / ticksPerSecond
        let position = min(dragSeconds ?? Double(state.positionTicks) / ticksPerSecond, runtime)

        return VStack(spacing: 4) {
            Slider(
                value: Binding(get: { position }, set: { dragSeconds = $0 }),
                in: 0 ... runtime,
                onEditingChanged: { isEditing in
                    // Seeks on release (spec §2).
                    guard !isEditing, let dragSeconds else { return }

                    // SwiftUI calls this during a view update, which drops state changes: the drag value stayed set
                    // and the slider stopped following the TV (QA, plan Task 7). So they wait for the update to end.
                    Task { @MainActor in
                        companion.seek(toTicks: Int(dragSeconds * ticksPerSecond))
                        self.dragSeconds = nil
                    }
                }
            )
            .tint(StarkfinTheme.accent)
            // VoiceOver adjusts this element, not the UISlider under it: the slider's own increment changes the
            // binding without ending the edit, so nothing was sent and the slider stopped following the TV.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue(Text(verbatim: "\(PlaybackTimeFormatter.clock(position)) of \(PlaybackTimeFormatter.clock(runtime))"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    companion.skip(bySeconds: CompanionRemote.skipForwardSeconds)
                case .decrement:
                    companion.skip(bySeconds: -CompanionRemote.skipBackSeconds)
                @unknown default:
                    break
                }
            }

            HStack {
                Text(dragSeconds.map { PlaybackTimeFormatter.elapsed(position: $0) } ?? state.elapsed)
                Spacer()
                Text((dragSeconds.flatMap { PlaybackTimeFormatter.remaining(position: $0, runtime: runtime) } ?? state.remaining) ?? "")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(StarkfinTheme.dimText)
            .accessibilityHidden(true)
        }
    }

    /// As the detail page's round buttons, they stop growing at the first accessibility size. An episode's five
    /// buttons don't fit across an iPhone at the larger text sizes, so the row then takes the largest size that fits
    /// rather than pushing the whole remote off the screen (QA).
    private func transport(_ state: CompanionRemoteState) -> some View {
        ViewThatFits(in: .horizontal) {
            transportRow(state, spacing: 16)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            transportRow(state, spacing: 12)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            transportRow(state, spacing: 8)
                .dynamicTypeSize(...DynamicTypeSize.large)
        }
    }

    private func transportRow(_ state: CompanionRemoteState, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            if state.buttons.contains(.previous) {
                remoteButton("Previous", systemImage: "backward.end.fill") {
                    companion.previous()
                }
            }

            if state.buttons.contains(.skipBack) {
                remoteButton("Back \(CompanionRemote.skipBackSeconds) seconds", systemImage: "gobackward.10") {
                    companion.skip(bySeconds: -CompanionRemote.skipBackSeconds)
                }
            }

            if companion.isReloading {
                // The TV is restarting the stream (NER-1031): the title stays, the play state says so.
                VStack(spacing: 4) {
                    ProgressView()
                    Text("Loading…")
                        .font(.caption)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
                .frame(minWidth: 64, minHeight: 64)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Loading")
            } else {
                Button {
                    companion.togglePlayPause()
                } label: {
                    Label(state.isPaused ? "Play" : "Pause", systemImage: state.isPaused ? "play.fill" : "pause.fill")
                        .labelStyle(StarkfinActionLabelStyle(shape: .circle, isProminent: true))
                }
            }

            if state.buttons.contains(.skipForward) {
                remoteButton("Forward \(CompanionRemote.skipForwardSeconds) seconds", systemImage: "goforward.30") {
                    companion.skip(bySeconds: CompanionRemote.skipForwardSeconds)
                }
            }

            if state.buttons.contains(.next) {
                remoteButton("Next", systemImage: "forward.end.fill") {
                    companion.next()
                }
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
    }

    private func remoteButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(StarkfinActionLabelStyle(shape: .circle))
        }
    }

    // MARK: - The list (NER-1028)

    @ViewBuilder
    private func listRow(_ row: CompanionRemoteRow, state: CompanionRemoteState) -> some View {
        switch row {
        case .audio:
            trackPicker(CompanionCopy.audio, systemImage: "waveform", options: state.audioOptions) { index in
                companion.selectAudio(index: index)
            }

        case .subtitles:
            trackPicker(CompanionCopy.subtitles, systemImage: "captions.bubble", options: state.subtitleOptions) { index in
                companion.selectSubtitles(index: index)
            }

        case .quality:
            qualityPicker

        case .volume:
            volumeSlider(state)

        case .mute:
            Toggle(isOn: Binding(get: { state.isMuted }, set: { _ in companion.toggleMute() })) {
                Label(CompanionCopy.mute, systemImage: "speaker.slash")
            }
            .tint(StarkfinTheme.accent)
        }
    }

    /// The playing title's tracks, the playing one ticked; the row reads the playing track (plan ruling P13).
    private func trackPicker(
        _ title: String,
        systemImage: String,
        options: [TrackOption],
        select: @escaping (Int) -> Void
    ) -> some View {
        Picker(
            selection: Binding(
                get: { options.first(where: \.isSelected)?.index },
                set: { index in
                    if let index {
                        select(index)
                    }
                }
            )
        ) {
            ForEach(options) { option in
                Text(option.title)
                    .tag(Optional(option.index))
            }
        } label: {
            Label(title, systemImage: systemImage)
        }
        .pickerStyle(.navigationLink)
    }

    /// The TV's own ladder; the current step ticked when the TV's transcode or the phone's last choice says (plan
    /// rulings Q1 and Q3).
    private var qualityPicker: some View {
        Picker(
            selection: Binding(
                get: { companion.currentQuality?.id },
                set: { id in
                    if let id, let option = QualityLadder.option(id: id) {
                        companion.selectQuality(option)
                    }
                }
            )
        ) {
            ForEach(CompanionRemoteList.qualityOptions) { option in
                Text(option.title)
                    .tag(Optional(option.id))
            }
        } label: {
            Label(CompanionCopy.quality, systemImage: "slider.horizontal.3")
        }
        .pickerStyle(.navigationLink)
    }

    private func volumeSlider(_ state: CompanionRemoteState) -> some View {
        let level = dragVolume ?? Double(state.volumeLevel ?? 0)

        return HStack(spacing: 8) {
            Image(systemName: "speaker.wave.2")
                .accessibilityHidden(true)

            volumeStepButton(.down, level: state.volumeLevel)

            Slider(
                value: Binding(get: { level }, set: { dragVolume = $0 }),
                in: 0 ... 100,
                onEditingChanged: { isEditing in
                    guard !isEditing, let dragVolume else { return }

                    // After the view update, as the position slider's seek.
                    Task { @MainActor in
                        companion.setVolume(Int(dragVolume.rounded()))
                        self.dragVolume = nil
                    }
                }
            )
            .tint(StarkfinTheme.accent)
            // VoiceOver adjusts this element, not the UISlider under it: the slider's own increment changes the
            // binding without ending the edit, so nothing was sent and the slider stopped following the TV.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CompanionCopy.volume)
            .accessibilityValue(Text(verbatim: "\(Int(level.rounded())) percent"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    companion.setVolume((state.volumeLevel ?? 0) + 10)
                case .decrement:
                    companion.setVolume((state.volumeLevel ?? 0) - 10)
                @unknown default:
                    break
                }
            }

            volumeStepButton(.up, level: state.volumeLevel)
        }
    }

    /// − or + beside the slider (NER-1033): `SetVolume` one step (1 %) from the level shown. `setVolume` holds the new
    /// level over reads that haven't caught up, as the slider's release does, so it doesn't jump back. Does nothing at
    /// 0 or 100.
    private func volumeStepButton(_ direction: CompanionVolumeStep.Direction, level: Int?) -> some View {
        let next = CompanionVolumeStep.level(from: level, direction: direction)

        return Button {
            if let next {
                companion.setVolume(next)
            }
        } label: {
            Image(systemName: direction == .up ? "plus" : "minus")
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        // Its own tap target inside the list row, not the whole row's.
        .buttonStyle(.borderless)
        .tint(StarkfinTheme.accent)
        .disabled(next == nil)
        .accessibilityLabel(direction == .up ? CompanionCopy.volumeUp : CompanionCopy.volumeDown)
    }
}
