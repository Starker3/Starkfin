//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

extension NavigationRoute {

    /// Media info sheet for the "•••" menu: file, studios and streams (spec 5.4).
    static func starkfinMediaInfo(item: BaseItemDto, source: MediaSourceInfo) -> NavigationRoute {
        NavigationRoute(
            id: "starkfinMediaInfo",
            style: .sheet
        ) {
            StarkfinMediaInfoView(item: item, source: source)
        }
    }
}

/// File and studio details plus each stream's codec line. Selecting a stream opens upstream's
/// stream details. Every row takes focus (file and studio rows are focusable, streams are buttons),
/// so the remote can scroll the whole sheet.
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

    private func row(_ title: String?, value: String) -> some View {
        HStack {
            if let title {
                Text(title)
            }
            Spacer()
            Text(value)
                .foregroundStyle(StarkfinTheme.dimText)
        }
        .font(.callout)
        .foregroundStyle(StarkfinTheme.text)
        .starkfinFocusRow()
        .focusable()
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(StarkfinTheme.dimText)
            .padding(.top, 16)
    }

    @ViewBuilder
    private func streamSection(_ title: String, streams: [MediaStream]?) -> some View {
        if let streams, streams.isNotEmpty {
            header(title)
            ForEach(streams, id: \.self) { stream in
                Button {
                    router.route(to: .mediaStreamInfo(mediaStream: stream))
                } label: {
                    HStack {
                        Text(stream.displayTitle ?? .emptyDash)
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.text)
                    .starkfinFocusRow()
                }
                .buttonStyle(.plain)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(source.displayTitle)
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundStyle(StarkfinTheme.text)

                header(L10n.file)
                if let fileName {
                    row(L10n.file, value: fileName)
                }
                if let container = source.container {
                    row(L10n.container, value: container)
                }
                if let size = source.size {
                    row(L10n.size, value: Int64(size).formatted(.byteCount(style: .file)))
                }
                if let bitrate = source.bitrate {
                    row(
                        L10n.bitrate,
                        value: "\((Double(bitrate) / 1_000_000).formatted(.number.precision(.fractionLength(1)))) Mbps"
                    )
                }

                if studios.isNotEmpty {
                    header(L10n.studios)
                    ForEach(studios, id: \.self) { studio in
                        row(nil, value: studio)
                    }
                }

                streamSection(L10n.video, streams: source.videoStreams)
                streamSection(L10n.audio, streams: source.audioStreams)
                streamSection(L10n.subtitles, streams: source.subtitleStreams)
            }
            .padding(60)
        }
        .background(StarkfinTheme.backgroundBottom.ignoresSafeArea())
    }
}
