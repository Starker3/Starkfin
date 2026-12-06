//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import JellyfinAPI
import StarkfinKit
import SwiftUI

/// The "Playing on" bar (iOS part 4 spec §2): iOS 26's tab-view bottom accessory, while the connected TV plays
/// something: the poster, the title, "Playing on Living Room" and play/pause. Tapping it opens the remote. With the tab bar
/// minimised (`.inline`), only the title and play/pause show (plan ruling P10).
@available(iOS 26.1, *)
struct StarkfinPlayingOnBar: View {

    @Environment(\.tabViewBottomAccessoryPlacement)
    private var placement

    @ScaledMetric(relativeTo: .subheadline)
    private var posterHeight: CGFloat = 36

    let companion: StarkfinCompanionStore

    var body: some View {
        if let state = companion.remoteState, let link = companion.link {
            HStack(spacing: 12) {
                Button {
                    companion.sheet = .remote
                } label: {
                    HStack(spacing: 10) {
                        if placement != .inline, let item = companion.connectedSession?.nowPlaying {
                            StarkfinCompanionPoster(item: item)
                                .frame(height: posterHeight)
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            Text(state.title.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)

                            if placement != .inline {
                                Text(CompanionCopy.playingOn(name: link.name))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(state.title.title), \(CompanionCopy.playingOn(name: link.name))"))
                .accessibilityHint("Opens the remote.")

                if companion.isReloading {
                    // The TV is restarting the stream (NER-1031): the title stays, the play state says so.
                    Text("Loading…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Loading")
                } else {
                    Button {
                        companion.togglePlayPause()
                    } label: {
                        Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(state.isPaused ? "Play" : "Pause")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
        }
    }
}

/// Puts the bar on the tabs, on iOS 26.1 and later (plan ruling P10). Applied straight to the `TabView`.
///
/// Its body reads only `showsBar`, which changes when the bar shows or hides: iOS rebuilds the bar whenever this body
/// runs again, losing a tap in progress (NER-993). What the bar shows is read inside `StarkfinPlayingOnBar`, which
/// updates in place.
struct StarkfinPlayingOnAccessory: ViewModifier {

    let companion: StarkfinCompanionStore

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
                .tabViewBottomAccessory(isEnabled: companion.showsBar) {
                    StarkfinPlayingOnBar(companion: companion)
                }
        } else {
            content
        }
    }
}

/// The now-playing title's poster (an episode's series'), for the bar and the remote. `ImageView` keeps its sources
/// from init, so `.id` rebuilds it when the title changes.
struct StarkfinCompanionPoster: View {

    let item: CompanionNowPlaying

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                ImageView(Self.url(for: item))
                    .scaledToFill()
            }
            .background(StarkfinTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.smallRadius))
            .id(item.seriesID ?? item.itemID)
    }

    static func url(for item: CompanionNowPlaying) -> URL? {
        guard let client = Container.shared.currentUserSession()?.client else { return nil }

        let request = Paths.getItemImage(
            itemID: item.seriesID ?? item.itemID,
            imageType: ImageType.primary.rawValue,
            parameters: Paths.GetItemImageParameters(maxWidth: 400)
        )
        return client.url(with: request)
    }
}
