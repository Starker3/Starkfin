//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinDetailMoreMenu.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// The detail page's "•••" (part 2 spec §3; NER-981): "Play on…" (part 4, first), Play from beginning, Shuffle, Version
/// (when there are several), Mark season watched, Go to series, and Media Info for Full profiles. For a Full profile of
/// an administrator, Swiftfin's Edit metadata and Refresh metadata too (part 1 spec D5). Audio and subtitles are chosen
/// in the player.
struct StarkfinDetailMoreMenu: View {

    @PlayMedia
    private var playMedia
    @Router
    private var router
    @Environment(\.starkfinCompanion)
    private var companion

    @ObservedObject
    var provider: StarkfinItemDetailProvider
    @ObservedObject
    var base: ItemContentGroupProvider

    let entries: [DetailMenuEntry]
    let showsAdminExtras: Bool
    /// iPhone: "Request more seasons" (part 3 spec §4, R5; plan ruling P12). `nil` on iPad, where it's in the row.
    var requestMore: StarkfinRequestMoreTarget?
    /// "Play on…", first (part 4 spec §1, plan ruling P16).
    var showsPlayOn = false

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
            if showsPlayOn, let companion {
                Button(CompanionCopy.playOnMenuTitle, systemImage: "tv") {
                    if let intent = StarkfinPlayButton.intent(base, fromBeginning: false) {
                        companion.showPlayOn(intent)
                    }
                }
            }

            ForEach(entries, id: \.self) { entry in
                content(for: entry)
            }

            if let requestMore {
                Button(StarkfinRequestMoreButton.title, systemImage: StarkfinRequestMoreButton.systemImage) {
                    router.route(to: requestMore.route)
                }
            }

            if showsAdminExtras {
                Section {
                    ItemActionButtons.view(for: .editMetadata)
                    ItemActionButtons.view(for: .refresh)
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(StarkfinActionLabelStyle(shape: .circle))
        }
        // Upstream's Edit and Refresh buttons read the page's provider.
        .environmentObject(base)
    }
}
