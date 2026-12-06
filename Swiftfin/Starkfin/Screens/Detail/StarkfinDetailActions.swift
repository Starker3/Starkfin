//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinDetailActions.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import JellyfinAPI
import StarkfinKit
import SwiftUI

/// The detail page's actions, in one row (part 2 spec §3): a wide Play/Resume, Trailer (only when there is one),
/// Watched and Favourite (upstream's buttons, restyled), "Request more seasons" on iPad (in "•••" on iPhone, part 3 R5)
/// and "•••".
struct StarkfinDetailActions: View {

    @StoredValue(.User.enabledTrailers)
    private var enabledTrailers: TrailerSelection

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize
    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    @Environment(\.starkfinSeerr)
    private var seerr
    /// The page's Seerr view of a series (part 3 plan ruling P3).
    @Environment(\.starkfinSeriesSeerr)
    private var seriesSeerr
    /// The TV companion: "Play on…" in "•••" (part 4 spec §1).
    @Environment(\.starkfinCompanion)
    private var companion

    /// Bumped by a request sent anywhere, so Seerr is asked again (NER-903).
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
        // Hidden once loaded with nothing to play (e.g. a series with only missing episodes).
        let showsPlayButton = item.presentPlayButton && (!provider.hasLoaded || base.playbackIntent != nil)
        let playItem = base.playbackIntent?.item
        let menuEntries = DetailMenu.entries(
            kind: kind,
            versionCount: playItem?.mediaSources?.count ?? 0,
            hasMediaSource: base.playbackIntent?.mediaSource != nil,
            // Not while a season the server doesn't have is shown (part 3 plan ruling P7).
            hasSeason: provider.selectedSeason != nil && seriesSeerr?.selectedMissingSeason == nil,
            hasSeries: item.seriesID != nil,
            // The Play button's own long press, offered in "•••" too (NER-981).
            canPlayFromBeginning: showsPlayButton && StarkfinPlayButton.resumes(base),
            canShuffle: item.canShuffle,
            isFullProfile: Container.shared.currentUserSession()?.user.starkfinProfileType == .full
        )
        // Swiftfin's Edit and Refresh metadata, for a Full profile of an administrator (part 1 spec D5).
        let showsAdminExtras = StarkfinExtras.showsAdminExtrasForCurrentUser && item.canEditMetadata
        // "Request more seasons" (NER-903): in the row on iPad, in "•••" on iPhone (part 3 spec §4, R5).
        let requestMore = requestMoreTarget(for: item)
        let rowRequestMore = horizontalSizeClass == .regular ? requestMore : nil
        let menuRequestMore = horizontalSizeClass == .regular ? nil : requestMore
        // "Play on…" whenever there's something to play (part 4 plan ruling P16).
        let showsPlayOn = showsPlayButton && companion != nil

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // At the accessibility text sizes the row ran wider than the screen and pushed the whole page off its
                // left edge: Play takes its own line, and the round buttons stop growing at the first of those sizes.
                VStack(alignment: .leading, spacing: 12) {
                    if showsPlayButton {
                        StarkfinPlayButton(base: base, pageKind: kind)
                    }

                    HStack(spacing: 10) {
                        roundButtons(
                            item: item,
                            trailers: trailers,
                            menuEntries: menuEntries,
                            showsAdminExtras: showsAdminExtras,
                            requestMore: rowRequestMore,
                            menuRequestMore: menuRequestMore,
                            showsPlayOn: showsPlayOn
                        )
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
            } else {
                HStack(spacing: 10) {
                    if showsPlayButton {
                        StarkfinPlayButton(base: base, pageKind: kind)
                    }

                    roundButtons(
                        item: item,
                        trailers: trailers,
                        menuEntries: menuEntries,
                        showsAdminExtras: showsAdminExtras,
                        requestMore: rowRequestMore,
                        menuRequestMore: menuRequestMore,
                        showsPlayOn: showsPlayOn
                    )
                }
            }
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .environmentObject(base)
        .frame(maxWidth: .infinity, alignment: .leading)
        // On the row, not the button: the button isn't there until the answer is (NER-903). The same answer gives the
        // season picker its missing seasons (part 3 plan ruling P3).
        .task(id: RequestMoreCheck(tmdbID: StarkfinRequestMoreButton.tmdbID(of: item), hasSeerr: seerr != nil, run: requestMoreRun)) {
            await seriesSeerr?.load(tmdbID: StarkfinRequestMoreButton.tmdbID(of: item), seerr: seerr)
        }
        // A request sent from the request page or the season picker: ask again, so the button goes once nothing is left.
        .onReceive(NotificationCenter.default.publisher(for: .starkfinSeerrRequestSent)) { _ in
            requestMoreRun += 1
        }
    }

    private struct RequestMoreCheck: Equatable {
        let tmdbID: Int?
        let hasSeerr: Bool
        let run: Int
    }

    /// "Request more seasons", once Seerr has said seasons are left (NER-903).
    private func requestMoreTarget(for item: BaseItemDto) -> StarkfinRequestMoreTarget? {
        guard seriesSeerr?.canRequestMore == true,
              let seerr,
              let tmdbID = StarkfinRequestMoreButton.tmdbID(of: item)
        else { return nil }

        return StarkfinRequestMoreTarget(seerr: seerr, tmdbID: tmdbID)
    }

    @ViewBuilder
    private func roundButtons(
        item: BaseItemDto,
        trailers: [StarkfinTrailerButton.Trailer],
        menuEntries: [DetailMenuEntry],
        showsAdminExtras: Bool,
        requestMore: StarkfinRequestMoreTarget?,
        menuRequestMore: StarkfinRequestMoreTarget?,
        showsPlayOn: Bool
    ) -> some View {
        if trailers.isNotEmpty {
            StarkfinTrailerButton(trailers: trailers)
        }

        // Watched and Favourite act on the page's own item (the show), so they're hidden while the hero and Play
        // show an episode picked from the list (NER-1063): there they'd mark the whole show, not that episode.
        let actsOnShownItem = base.selectedEpisode == nil

        if item.canBePlayed, actsOnShownItem {
            ItemActionButtons.Played()
                .labelStyle(StarkfinActionLabelStyle(shape: .circle))
        }

        if item.canBeFavorited, actsOnShownItem {
            ItemActionButtons.Favorited()
                .labelStyle(StarkfinActionLabelStyle(shape: .circle))
        }

        // iPad: after Favourite, as on the Apple TV (NER-903).
        if let requestMore {
            StarkfinRequestMoreButton(target: requestMore)
        }

        if menuEntries.isNotEmpty || showsAdminExtras || menuRequestMore != nil || showsPlayOn {
            StarkfinDetailMoreMenu(
                provider: provider,
                base: base,
                entries: menuEntries,
                showsAdminExtras: showsAdminExtras,
                requestMore: menuRequestMore,
                showsPlayOn: showsPlayOn
            )
        }
    }
}

/// Plays the page's play target: the item itself, or the next-up episode on a show's page ("Resume S2:E3"). Long press
/// offers Play from beginning when Play would resume.
struct StarkfinPlayButton: View {

    @PlayMedia
    private var playMedia

    @Environment(\.starkfinCompanion)
    private var companion

    @ObservedObject
    var base: ItemContentGroupProvider

    let pageKind: HeroMetadata.Kind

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
        let title = PlayButtonLabel.title(
            pageKind: pageKind,
            seasonNumber: target?.parentIndexNumber,
            episodeNumber: target?.indexNumber,
            playbackPositionTicks: target?.userData?.playbackPositionTicks
        )

        // "Play on Living Room" while connected (part 4 spec §1, plan ruling P4).
        return companion?.playTitle(title) ?? title
    }

    private func play(fromBeginning: Bool) {
        guard let intent = Self.intent(base, fromBeginning: fromBeginning) else { return }

        playMedia(intent: intent)
    }

    var body: some View {
        Button {
            play(fromBeginning: false)
        } label: {
            Label(title, systemImage: "play.fill")
        }
        .labelStyle(StarkfinActionLabelStyle(shape: .pill, isProminent: true))
        .contextMenu {
            if Self.resumes(base) {
                Button(L10n.playFromBeginning, systemImage: "gobackward") {
                    play(fromBeginning: true)
                }
            }

            // Beside Play from beginning (part 4 spec §1, plan ruling P16).
            if let companion {
                Button(CompanionCopy.playOnMenuTitle, systemImage: "tv") {
                    if let intent = Self.intent(base, fromBeginning: false) {
                        companion.showPlayOn(intent)
                    }
                }
            }
        }
    }
}
