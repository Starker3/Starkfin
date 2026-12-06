//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import JellyfinAPI
import SwiftUI

/// The hero's action row (spec 5.4): Play / Resume, Trailer (only if there is one), Watched,
/// Favourite, Request more seasons (series, NER-903) and the "•••" menu. Watched and Favourite are upstream's buttons, restyled.
struct StarkfinDetailActions: View {

    private enum Focus {
        static let trailer = "starkfin-detail-trailer"
        static let watched = "starkfin-detail-watched"
        static let favourite = "starkfin-detail-favourite"
        static let requestMore = "starkfin-detail-request-more"
        static let more = "starkfin-detail-more"
    }

    @FocusState
    private var focused: String?

    @StoredValue(.User.enabledTrailers)
    private var enabledTrailers: TrailerSelection

    @Environment(\.starkfinSeerr)
    private var seerr
    /// The page's Seerr view of a series: "Request more seasons" and the season picker share it (NER-986).
    @Environment(\.starkfinSeriesSeerr)
    private var seriesSeerr
    @State
    private var requestMoreRun = 0

    @ObservedObject
    var provider: StarkfinItemDetailProvider
    @ObservedObject
    var base: ItemContentGroupProvider

    var body: some View {
        let item = base.item
        let kind = HeroMetadata(item: item).kind
        let trailers = StarkfinTrailerButton.trailers(for: base, enabled: enabledTrailers)
        let playItem = base.playbackIntent?.item
        // Hidden once loaded with nothing to play (e.g. a series with only missing episodes);
        // while loading it stays so focus has its usual first stop.
        let showsPlayButton = item.presentPlayButton && (!provider.hasLoaded || base.playbackIntent != nil)
        let menuEntries = DetailMenu.entries(
            kind: kind,
            versionCount: playItem?.mediaSources?.count ?? 0,
            hasMediaSource: base.playbackIntent?.mediaSource != nil,
            // Not while a season the server doesn't have is shown (NER-986): it would mark the last real season.
            hasSeason: provider.selectedSeason != nil && seriesSeerr?.selectedMissingSeason == nil,
            hasSeries: item.seriesID != nil,
            // The Play button's own long press, offered in "•••" too (NER-981).
            canPlayFromBeginning: showsPlayButton && StarkfinPlayButton.resumes(base),
            canShuffle: item.canShuffle,
            isFullProfile: Container.shared.currentUserSession()?.user.starkfinProfileType == .full
        )

        HStack(spacing: 28) {
            if showsPlayButton {
                StarkfinPlayButton(
                    base: base,
                    pageKind: kind,
                    isFocused: focused == StarkfinItemDetailView.Focus.play
                )
                .coordinatedFocus(StarkfinItemDetailView.Focus.play, selection: $focused)
            }

            if trailers.isNotEmpty {
                StarkfinTrailerButton(trailers: trailers, isFocused: focused == Focus.trailer)
                    .focused($focused, equals: Focus.trailer)
            }

            if item.canBePlayed {
                ItemActionButtons.Played()
                    .labelStyle(StarkfinActionLabelStyle(shape: .circle, isFocused: focused == Focus.watched))
                    .focused($focused, equals: Focus.watched)
            }

            if item.canBeFavorited {
                ItemActionButtons.Favorited()
                    .labelStyle(StarkfinActionLabelStyle(shape: .circle, isFocused: focused == Focus.favourite))
                    .focused($focused, equals: Focus.favourite)
            }

            // Seasons Seerr can still get (NER-903), once Seerr has said so.
            if seriesSeerr?.canRequestMore == true, let seerr, let tmdbID = StarkfinRequestMoreButton.tmdbID(of: item) {
                StarkfinRequestMoreButton(seerr: seerr, tmdbID: tmdbID, isFocused: focused == Focus.requestMore)
                    .focused($focused, equals: Focus.requestMore)
            }

            if menuEntries.isNotEmpty {
                StarkfinDetailMoreMenu(
                    provider: provider,
                    base: base,
                    entries: menuEntries,
                    isFocused: focused == Focus.more
                )
                .focused($focused, equals: Focus.more)
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .environmentObject(base)
        // Full width so Up from a season chip, episode or poster to the right of the buttons
        // still lands here (on the nearest button). The buttons stay left-aligned.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        // On the row, not the button: the button isn't there until the answer is (NER-903). The same answer gives the
        // season picker its missing seasons (NER-986).
        .task(id: RequestMoreCheck(tmdbID: StarkfinRequestMoreButton.tmdbID(of: item), hasSeerr: seerr != nil, run: requestMoreRun)) {
            await seriesSeerr?.load(tmdbID: StarkfinRequestMoreButton.tmdbID(of: item), seerr: seerr)
        }
        // A request sent from the request page or the season picker: check again, so the button goes once nothing
        // is left.
        .onReceive(NotificationCenter.default.publisher(for: .starkfinSeerrRequestSent)) { _ in
            requestMoreRun += 1
        }
    }

    private struct RequestMoreCheck: Equatable {
        let tmdbID: Int?
        let hasSeerr: Bool
        let run: Int
    }
}

/// Plays the page's play target: the item itself, or the next-up episode on a series page.
/// Reuses upstream's playback intent and player presentation.
struct StarkfinPlayButton: View {

    @PlayMedia
    private var playMedia

    @ObservedObject
    var base: ItemContentGroupProvider

    let pageKind: HeroMetadata.Kind
    let isFocused: Bool

    private var resumeTicks: Int? {
        base.playbackIntent?.item.userData?.playbackPositionTicks
    }

    /// Whether Play resumes, so Play from beginning is offered (its long press, and "•••", NER-981).
    static func resumes(_ base: ItemContentGroupProvider) -> Bool {
        (base.playbackIntent?.item.userData?.playbackPositionTicks ?? 0) > 0
    }

    /// The page's playback intent, from the start when `fromBeginning`. `nil` with nothing to play.
    @MainActor
    static func intent(_ base: ItemContentGroupProvider, fromBeginning: Bool) -> PlaybackIntent? {
        guard var intent = base.playbackIntent else {
            base.logger.error("Play selected with no playback intent")
            return nil
        }

        if fromBeginning {
            intent.configuration.startSeconds = .zero
        }

        return intent
    }

    private var title: String {
        let target = base.playbackIntent?.item

        return PlayButtonLabel.title(
            pageKind: pageKind,
            seasonNumber: target?.parentIndexNumber,
            episodeNumber: target?.indexNumber,
            playbackPositionTicks: resumeTicks
        )
    }

    private func play(fromBeginning: Bool = false) {
        guard let intent = Self.intent(base, fromBeginning: fromBeginning) else { return }

        playMedia(intent: intent)
    }

    var body: some View {
        Button {
            play()
        } label: {
            Label(title, systemImage: "play.fill")
        }
        .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isFocused, isProminent: true))
        .contextMenu {
            if Self.resumes(base) {
                Button(L10n.playFromBeginning, systemImage: "gobackward") {
                    play(fromBeginning: true)
                }
            }
        }
    }
}
