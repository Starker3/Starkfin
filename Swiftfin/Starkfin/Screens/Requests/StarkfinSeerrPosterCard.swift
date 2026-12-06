//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Requests/StarkfinSeerrPosterCard.swift at 7c0244d7. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin/Starkfin/Screens/Cards/StarkfinCard.swift at 7c0244d7. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// A TMDB poster card for Seerr titles (part 3 spec §1), in part 2's card shape: the poster, then the title (one
/// line) and the status badge below it. Its width comes from its container (a row's card width, or a grid column).
/// Posters load at `w342` (A10X: display size). Long press opens `menu` with the poster as its preview (NER-901).
struct StarkfinSeerrPosterCard: View {

    let title: String
    let posterPath: String?
    let mediaType: SeerrMediaType?
    let badge: SeerrBadge?
    /// A spinner over the poster while pressing it looks the title up (NER-868 L1).
    var isOpening = false
    /// The long-press menu (NER-901). `nil` for none (Search's row).
    var menu: (() -> AnyView)?
    let action: () -> Void

    /// "Dune, Movie, Pending approval" (spec §8).
    private var accessibilityText: String {
        let kind: CardAccessibility.Kind = switch mediaType {
        case .movie?: .movie
        case .tv?: .series
        case nil: .other
        }

        return CardAccessibility.label(
            title: title.trimmingCharacters(in: .whitespaces),
            kind: kind,
            detail: badge?.title,
            playedPercentage: nil,
            isPlayed: false
        )
    }

    private func posterImage(failureIcon: Bool) -> some View {
        ImageView(TMDBImage.url(path: posterPath, size: .poster))
            .placeholder { _ in
                StarkfinTheme.surface
            }
            .failure {
                StarkfinTheme.surface
                    .overlay {
                        if failureIcon {
                            Image(systemName: "film")
                                .font(.title2)
                                .foregroundStyle(StarkfinTheme.dimText)
                        }
                    }
            }
            // `ImageView` keeps its sources from init; the card often exists before its poster path arrives.
            .id(posterPath)
            .aspectRatio(contentMode: .fill)
    }

    private var poster: some View {
        // As `StarkfinCard`: a clear box at the poster ratio sets the size, and the picture fills exactly that.
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                posterImage(failureIcon: true)
            }
            .overlay {
                if isOpening {
                    ZStack {
                        Color.black.opacity(0.5)
                        ProgressView()
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius))
            .contentShape([.interaction, .accessibility], RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius))
    }

    private var button: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                poster

                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(1)

                if let badge {
                    StarkfinStatusBadge(badge: badge)
                } else {
                    // The badge's line is kept so a row's cards are even, as `StarkfinCard` keeps its title's: a row
                    // takes its height from its first card, and a later card with a badge got a smaller poster.
                    StarkfinStatusBadge(badge: .requested)
                        .hidden()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityText))
        }
        .buttonStyle(StarkfinPressableButtonStyle())
    }

    var body: some View {
        if let menu {
            button
                .contextMenu {
                    menu()
                } preview: {
                    posterImage(failureIcon: false)
                        .frame(width: 220, height: 330)
                        .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius))
                }
        } else {
            button
        }
    }
}
