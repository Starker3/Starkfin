//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

extension ItemActionButtons {

    struct Playback: View {

        @EnvironmentObject
        private var provider: ItemContentGroupProvider

        @Default(.VideoPlayer.Playback.appMaximumBitrate)
        private var appMaximumBitrate

        @ViewContextContains(.isInMenu)
        private var isInMenu

        private var mediaSources: [MediaSourceInfo] {
            provider.playbackIntent?.item.mediaSources ?? []
        }

        // TODO: Fix External Audio Tracks & Re-Enable
        private var audioStreams: [MediaStream] {
            provider.playbackIntent?.mediaSource?.audioStreams?.filter { $0.isExternal != true } ?? []
        }

        private var subtitleStreams: [MediaStream] {
            provider.playbackIntent?.mediaSource?.subtitleStreams ?? []
        }

        private var supportedBitrates: [PlaybackBitrate] {
            provider.playbackIntent?.mediaSource?.supportedBitrates ?? []
        }

        /// Starkfin (Apple TV and iOS): what will play, as the player will choose it: the pick made here, else the
        /// show's remembered track, else the automatic choice for that audio (track selection spec, rules 1, 2 and 4).
        private var shownTracks: MediaPlaybackPreferences.Selection? {
            guard let intent = provider.playbackIntent, let source = intent.mediaSource else { return nil }

            let remembered = StarkfinSeriesTracks.rememberedSelection(for: intent.item, in: source)

            return MediaPlaybackPreferences.current.selection(
                in: source,
                audio: intent.configuration.audioStreamIndex ?? remembered.audio,
                subtitle: intent.configuration.subtitleStreamIndex ?? remembered.subtitle
            )
        }

        private var audioStreamSelection: Binding<Int?> {
            Binding(
                get: { shownTracks?.audio ?? audioStreams.first?.index },
                set: { provider.select(.audioStreamIndex($0)) }
            )
        }

        private var subtitleStreamSelection: Binding<Int?> {
            Binding(
                get: { shownTracks?.subtitle ?? -1 },
                set: { provider.select(.subtitleStreamIndex($0)) }
            )
        }

        private var versionPicker: some View {
            Picker(
                selection: Binding(
                    get: { provider.playbackIntent?.mediaSource },
                    set: { provider.select(.mediaSource($0)) }
                )
            ) {
                ForEach(mediaSources) { mediaSource in
                    Text(mediaSource.displayTitle)
                        .tag(mediaSource as MediaSourceInfo?)
                }
            } label: {
                Text(L10n.version)

                Text(provider.playbackIntent?.mediaSource?.displayTitle ?? L10n.none)
            }
            .pickerStyle(.menu)
        }

        private var qualityPicker: some View {
            Picker(
                selection: Binding(
                    get: { provider.playbackIntent?.configuration.requestedBitrate ?? appMaximumBitrate },
                    set: { provider.select(.bitrate($0)) }
                )
            ) {
                ForEach(supportedBitrates, id: \.rawValue) { bitrate in
                    Text(bitrate.displayTitle)
                        .tag(bitrate)
                }
            } label: {
                Text(L10n.playbackQuality)
                Text(provider.playbackIntent?.configuration.requestedBitrate.displayTitle)
            }
            .pickerStyle(.menu)
        }

        private func trackPicker(
            _ title: String,
            streams: [MediaStream],
            names: [Int: String],
            selection: Binding<Int?>
        ) -> some View {
            // Plain names, not Jellyfin's "English - SUBRIP" (NER-1064); "None" (index -1) keeps its own.
            func name(of stream: MediaStream) -> String {
                guard let index = stream.index else { return L10n.unknown }

                return index < 0 ? L10n.none : names[index] ?? L10n.unknown
            }

            return Picker(selection: selection) {
                ForEach(streams, id: \.index) { stream in
                    Text(name(of: stream))
                        .tag(stream.index as Int?)
                }
            } label: {
                Text(title)

                if let selectedStream = streams.first(where: { $0.index == selection.wrappedValue }) {
                    Text(name(of: selectedStream))
                }
            }
            .pickerStyle(.menu)
        }

        var body: some View {
            // Named over the whole lists, so tracks that share a name get what tells them apart.
            let audioNames = StarkfinTrackNames.audio(audioStreams)
            let subtitleNames = StarkfinTrackNames.subtitles(subtitleStreams)

            return Menu(
                ItemActionButton.playback.displayTitle,
                systemImage: ItemActionButton.playback.systemImage
            ) {
                Section(L10n.source) {
                    if mediaSources.count > 1 {
                        versionPicker
                    }

                    qualityPicker
                }

                if audioStreams.isNotEmpty || subtitleStreams.isNotEmpty {
                    Section(L10n.tracks) {
                        if audioStreams.isNotEmpty {
                            trackPicker(
                                L10n.audio,
                                streams: audioStreams,
                                names: audioNames,
                                selection: audioStreamSelection
                            )
                        }

                        if subtitleStreams.isNotEmpty {
                            trackPicker(
                                L10n.subtitles,
                                streams: subtitleStreams.prepending(.none),
                                names: subtitleNames,
                                selection: subtitleStreamSelection
                            )
                        }
                    }
                }
            }
            .if(!isInMenu && UIDevice.isTV) { menu in
                menu.menuStyle(.button)
            }
        }
    }
}
