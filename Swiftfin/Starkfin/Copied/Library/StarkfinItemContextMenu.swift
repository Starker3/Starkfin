//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Library/StarkfinItemContextMenu.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import JellyfinAPI
import SwiftUI

/// The long-press menu on a poster or episode card (NER-891), in place of upstream's on the TV:
/// Play or Resume, Play from beginning, Mark watched, Go to series, Favourite, Shuffle, and Media info
/// for Full profiles. Every profile gets the rest.
struct StarkfinItemContextMenu: View {

    @PlayMedia
    private var playMedia
    @Router
    private var router
    @Environment(\.starkfinDidOpenSearchResult)
    private var didOpenSearchResult

    @SharedBaseItem
    private var item: BaseItemDto

    init(item: BaseItemDto) {
        self.item = item
    }

    private var isFavorite: Bool {
        item.userData?.isFavorite == true
    }

    private var isPlayed: Bool {
        item.userData?.isPlayed == true
    }

    private var hasResumePosition: Bool {
        item.isPlayable && (item.userData?.playbackPositionTicks ?? 0) > 0
    }

    private var isFullProfile: Bool {
        Container.shared.currentUserSession()?.user.starkfinProfileType == .full
    }

    var body: some View {
        if StarkfinPosterPlay.canPlay(item) {
            Button(hasResumePosition ? L10n.resume : L10n.play, systemImage: "play.fill") {
                play(fromBeginning: false)
            }
        }

        if hasResumePosition {
            Button(L10n.playFromBeginning, systemImage: "gobackward") {
                play(fromBeginning: true)
            }
        }

        if item.canBePlayed {
            Button(isPlayed ? L10n.markAsUnplayed : L10n.markAsPlayed, systemImage: isPlayed ? "circle" : "checkmark.circle") {
                Task {
                    await toggleIsPlayed()
                }
            }
        }

        if item.type == .episode, let seriesID = item.seriesID {
            Button(L10n.goToSeries, systemImage: "tv") {
                router.route(to: .item(item: BaseItemDto(id: seriesID, name: item.seriesName, type: .series)))
            }
        }

        if item.id != nil {
            Button(isFavorite ? L10n.removeFromFavorites : L10n.addToFavorites, systemImage: isFavorite ? "heart.slash" : "heart") {
                Task {
                    await toggleIsFavorite()
                }
            }
        }

        ShuffleButton(item: item)

        if isFullProfile, item.isPlayable {
            Button("Media Info", systemImage: "info.circle") {
                Task {
                    await showMediaInfo()
                }
            }
        }
    }

    private func play(fromBeginning: Bool) {
        let item = item

        // Playing from a search result's menu saves the search (NER-1060); Media info and Go to series don't.
        didOpenSearchResult?()

        Task {
            guard let intent = await StarkfinPosterPlay.intent(for: item, fromBeginning: fromBeginning) else { return }

            playMedia(intent: intent)
        }
    }

    /// Row items rarely carry their media sources, so the full item is fetched first.
    @MainActor
    private func showMediaInfo() async {
        guard let session = Container.shared.currentUserSession() else { return }

        do {
            let entry = try await session.getFullItem(item)
            let full = entry.snapshot

            guard let source = full.mediaSources?.first else { return }

            router.route(to: .starkfinMediaInfo(item: full, source: source))
        } catch {
            session.itemActionErrors.send(error)
        }
    }

    @MainActor
    private func toggleIsPlayed() async {
        guard let session = Container.shared.currentUserSession() else { return }

        do {
            try await session.setPlayed($item, to: !isPlayed)
        } catch {
            session.itemActionErrors.send(error)
        }
    }

    @MainActor
    private func toggleIsFavorite() async {
        guard let session = Container.shared.currentUserSession() else { return }

        do {
            try await session.setFavorite($item, to: !isFavorite)
        } catch {
            session.itemActionErrors.send(error)
        }
    }
}
