//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinMediaInfoView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

extension NavigationRoute {

    /// Media Info, from a card's long-press menu and the detail page's "•••" (Full profiles only): file, studios and
    /// streams, as on the Apple TV.
    static func starkfinMediaInfo(item: BaseItemDto, source: MediaSourceInfo) -> NavigationRoute {
        NavigationRoute(
            id: "starkfinMediaInfo",
            style: .sheet
        ) {
            StarkfinMediaInfoView(item: item, source: source)
        }
    }
}

/// The Apple TV's media info, as a touch list. A stream opens upstream's stream details.
struct StarkfinMediaInfoView: View {

    @Router
    private var router

    let item: BaseItemDto
    let source: MediaSourceInfo

    private var fileName: String? {
        source.path.map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    /// Studio names in server order, each once (`ForEach` uses the name as its id).
    private var studios: [String] {
        var seen = Set<String>()
        return (item.studios ?? []).compactMap(\.name).filter { seen.insert($0).inserted }
    }

    var body: some View {
        List {
            Section(L10n.file) {
                if let fileName {
                    LabeledContent(L10n.file, value: fileName)
                }
                if let container = source.container {
                    LabeledContent(L10n.container, value: container)
                }
                if let size = source.size {
                    LabeledContent(L10n.size, value: Int64(size).formatted(.byteCount(style: .file)))
                }
                if let bitrate = source.bitrate {
                    LabeledContent(
                        L10n.bitrate,
                        value: "\((Double(bitrate) / 1_000_000).formatted(.number.precision(.fractionLength(1)))) Mbps"
                    )
                }
            }

            if studios.isNotEmpty {
                Section(L10n.studios) {
                    ForEach(studios, id: \.self) { studio in
                        Text(studio)
                    }
                }
            }

            streamSection(L10n.video, streams: source.videoStreams)
            streamSection(L10n.audio, streams: source.audioStreams)
            streamSection(L10n.subtitles, streams: source.subtitleStreams)
        }
        .foregroundStyle(StarkfinTheme.text)
        .scrollContentBackground(.hidden)
        .starkfinBackground()
        .navigationTitle(source.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func streamSection(_ title: String, streams: [MediaStream]?) -> some View {
        if let streams, streams.isNotEmpty {
            Section(title) {
                ForEach(streams, id: \.self) { stream in
                    Button {
                        router.route(to: .mediaStreamInfo(mediaStream: stream))
                    } label: {
                        HStack {
                            Text(stream.displayTitle ?? .emptyDash)
                                .foregroundStyle(StarkfinTheme.text)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(StarkfinTheme.dimText)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }
}
