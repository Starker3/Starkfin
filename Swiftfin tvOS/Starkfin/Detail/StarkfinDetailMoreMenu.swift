//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import SwiftUI

/// The "•••" menu (spec 5.4): play from beginning and shuffle (the long-press menu's, NER-981), versions,
/// media info (Full profiles), mark season watched, go to series.
/// No audio or subtitle choices here; those live in the player (spec 5.4, M3).
struct StarkfinDetailMoreMenu: View {

    @PlayMedia
    private var playMedia
    @Router
    private var router

    @ObservedObject
    var provider: StarkfinItemDetailProvider
    @ObservedObject
    var base: ItemContentGroupProvider

    let entries: [DetailMenuEntry]
    let isFocused: Bool

    private var mediaSources: [MediaSourceInfo] {
        base.playbackIntent?.item.mediaSources ?? []
    }

    /// Upstream's media-version selection (`ItemContentGroupProvider.select`).
    private var versionSelection: Binding<MediaSourceInfo?> {
        Binding(
            get: { base.playbackIntent?.mediaSource },
            set: { base.select(.mediaSource($0)) }
        )
    }

    @ViewBuilder
    private func content(for entry: DetailMenuEntry) -> some View {
        switch entry {
        case .playFromBeginning:
            // As the Play button's long press does.
            Button(L10n.playFromBeginning, systemImage: "gobackward") {
                if let intent = StarkfinPlayButton.intent(base, fromBeginning: true) {
                    playMedia(intent: intent)
                }
            }

        case .shuffle:
            ShuffleButton(item: base.item)

        case .versions:
            Picker(selection: versionSelection) {
                ForEach(mediaSources) { source in
                    Text(source.displayTitle)
                        .tag(source as MediaSourceInfo?)
                }
            } label: {
                Text(L10n.version)
                Text(base.playbackIntent?.mediaSource?.displayTitle ?? L10n.none)
            }
            .pickerStyle(.menu)

        case .mediaInfo:
            if let source = base.playbackIntent?.mediaSource {
                Button("Media Info", systemImage: "info.circle") {
                    router.route(to: .starkfinMediaInfo(item: base.item, source: source))
                }
            }

        case .markSeasonWatched:
            if let season = provider.selectedSeason {
                let seasonItem = season.library.parent

                Button(
                    DetailMenu.seasonToggleTitle(
                        seasonName: seasonItem.displayTitle,
                        isPlayed: seasonItem.userData?.isPlayed == true
                    ),
                    systemImage: "checkmark.circle"
                ) {
                    Task {
                        await provider.toggleSelectedSeasonPlayed()
                    }
                }
            }

        case .goToSeries:
            if let seriesID = base.item.seriesID {
                Button(L10n.goToSeries, systemImage: "tv") {
                    router.route(
                        to: .item(item: BaseItemDto(id: seriesID, name: base.item.seriesName, type: .series))
                    )
                }
            }
        }
    }

    var body: some View {
        Menu {
            ForEach(entries, id: \.self) { entry in
                content(for: entry)
            }
        } label: {
            Label(L10n.menu, systemImage: "ellipsis")
                .labelStyle(StarkfinActionLabelStyle(shape: .circle, isFocused: isFocused))
        }
        .menuStyle(.button)
    }
}
