//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// A TMDB poster card for Seerr titles: the poster lifts with the native tvOS focus effect and the
/// Starkfin focus border; title and optional status badge sit below (spec 4, 5.7).
/// Posters load at `w342` (A10X: display size).
struct StarkfinSeerrPosterCard: View {

    static let width: CGFloat = 220

    let title: String
    let posterPath: String?
    let badge: SeerrBadge?
    /// A spinner over the poster while pressing it looks the title up (NER-868 L1).
    var isOpening = false
    /// Play/Pause on the card (NER-901). `nil` leaves the press to the system.
    var playAction: (() -> Void)?
    /// The long-press menu (NER-901).
    var menu: (() -> AnyView)?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Two top-level views: tvOS lifts the poster and keeps the text below it.
            poster

            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(1)

                if let badge {
                    StarkfinStatusBadge(badge: badge)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.roundedRectangle)
        .onPlayPauseCommand(perform: playAction)
        .if(menu != nil) { button in
            button.contextMenu {
                menu?()
            } preview: {
                previewImage
            }
        }
        .frame(width: Self.width)
    }

    /// The long-press menu's preview: the poster alone, larger.
    private var previewImage: some View {
        ImageView(TMDBImage.url(path: posterPath, size: .poster))
            .placeholder { _ in
                StarkfinTheme.surface
            }
            .failure {
                StarkfinTheme.surface
            }
            .aspectRatio(contentMode: .fill)
            .frame(width: 320, height: 480)
            .clipShape(RoundedRectangle(cornerRadius: StarkfinFocusBorder.cornerRadius, style: .continuous))
    }

    private var poster: some View {
        ImageView(TMDBImage.url(path: posterPath, size: .poster))
            .placeholder { _ in
                StarkfinTheme.surface
            }
            .failure {
                StarkfinTheme.surface
                    .overlay {
                        Image(systemName: "film")
                            .font(.largeTitle)
                            .foregroundStyle(StarkfinTheme.dimText)
                    }
            }
            // `ImageView` keeps its sources from init; the card often exists before its poster path
            // arrives, so rebuild the image when the path changes.
            .id(posterPath)
            .aspectRatio(contentMode: .fill)
            .frame(width: Self.width, height: Self.width * 1.5)
            .overlay {
                if isOpening {
                    ZStack {
                        Color.black.opacity(0.5)
                        ProgressView()
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: StarkfinFocusBorder.cornerRadius, style: .continuous))
            .starkfinFocusBorder()
            .hoverEffect(.highlight)
            .accessibilityLabel(title)
    }
}
