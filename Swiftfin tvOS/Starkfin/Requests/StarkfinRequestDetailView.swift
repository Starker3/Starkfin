//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// Spec 5.7 request detail: the Jellyfin detail page's look (full-bleed backdrop fading into the
/// background, details line, overview) with the TMDB poster, and a Request button that becomes the
/// request's status. No 4K, advanced options or issues.
struct StarkfinRequestDetailView: View {

    @StateObject
    private var viewModel: StarkfinRequestDetailViewModel

    init(viewModel: StarkfinRequestDetailViewModel) {
        self._viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
            case .loading:
                ProgressView()
                    .starkfinPushedPageFocusHolder()

            case let .content(details):
                // The same container and sizing as the Jellyfin detail page (`StarkfinDetailHero`):
                // a scroll view that ignores the horizontal and top safe area, and a hero sized only
                // vertically. `containerRelativeFrame` subtracts the 80 pt side insets, so sizing the
                // hero horizontally made it 1760 pt wide from x = 0 and left the backdrop 160 pt short
                // of the right edge. Full width, the backdrop centres and its `ignoresSafeArea`
                // reaches both edges. The hero fills the screen, so nothing scrolls.
                ScrollView {
                    StarkfinRequestHero(viewModel: viewModel, details: details)
                        .frame(maxWidth: .infinity)
                        .containerRelativeFrame(.vertical)
                }
                .scrollDisabled(true)
                .scrollIndicators(.hidden)
                .ignoresSafeArea(.container, edges: [.horizontal, .top])

            case .error:
                StarkfinInlineError(message: SeerrErrorMessage.loadTitle) {
                    Task {
                        await viewModel.load()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
        .task {
            if viewModel.details == nil {
                await viewModel.load()
            }
        }
        .errorMessage($viewModel.actionError)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

/// The hero: poster beside the title, details line, a 3-line overview and the request action.
struct StarkfinRequestHero: View {

    private enum Layout {
        static let posterWidth: CGFloat = 300
        static let textMaxWidth: CGFloat = 1100
    }

    @ObservedObject
    var viewModel: StarkfinRequestDetailViewModel

    let details: SeerrMediaDetails

    @FocusState
    private var isRequestFocused: Bool
    @State
    private var isChoosingSeasons = false

    private var options: SeerrRequestOptions {
        SeerrRequestRules.options(mediaType: viewModel.mediaType, details: details)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 60) {
            poster

            VStack(alignment: .leading, spacing: 20) {
                Text(details.displayTitle)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(2)

                let line = HeroMetadataFormatter.line(for: HeroMetadata(seerr: details, mediaType: viewModel.mediaType))
                if line.isNotEmpty {
                    Text(line)
                        .font(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(StarkfinTheme.dimText)
                        .lineLimit(1)
                }

                if let overview = details.overview, overview.isNotEmpty {
                    Text(overview)
                        .font(.callout)
                        .foregroundStyle(StarkfinTheme.text)
                        .lineLimit(3)
                        .frame(maxWidth: Layout.textMaxWidth, alignment: .leading)
                }

                actions
                    .padding(.top, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .edgePadding(.horizontal)
        .padding(.bottom, 60)
        .background(alignment: .top) {
            StarkfinHeroBackdrop(sources: backdropSources)
        }
    }

    private var actions: some View {
        HStack(spacing: 28) {
            if let badge = viewModel.requestedBadge {
                StarkfinStatusBadge(badge: badge, size: .regular)
            } else {
                if options.canRequest {
                    Button {
                        requestSelected()
                    } label: {
                        Label(viewModel.isRequesting ? "Requesting…" : "Request", systemImage: "plus")
                    }
                    .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isRequestFocused, isProminent: true))
                    .buttonStyle(StarkfinPressableButtonStyle())
                    .focused($isRequestFocused)
                }

                if let badge = options.badge {
                    StarkfinStatusBadge(badge: badge, size: .regular)
                }

                // A show with no seasons to request yet: say so rather than show an empty row (NER-868 L3).
                if let note = SeerrRequestRules.note(mediaType: viewModel.mediaType, details: details) {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
            }
        }
        // Only a status to show: the row holds focus itself.
        .starkfinPushedPageFocusHolder(viewModel.requestedBadge != nil || !options.canRequest)
        .focusSection()
        .confirmationDialog("Request", isPresented: $isChoosingSeasons, titleVisibility: .visible) {
            ForEach(SeerrRequestRules.seasonChoices(requestableSeasons: options.requestableSeasons), id: \.self) { choice in
                Button(choice.title) {
                    Task {
                        await viewModel.request(choice)
                    }
                }
            }

            Button(L10n.cancel, role: .cancel) {}
        }
    }

    /// Movies are requested straight away; shows open the season picker first.
    private func requestSelected() {
        switch viewModel.mediaType {
        case .movie:
            Task {
                await viewModel.request()
            }

        case .tv:
            isChoosingSeasons = true
        }
    }

    private var poster: some View {
        ImageView(TMDBImage.url(path: details.posterPath, size: .largePoster))
            .placeholder { _ in
                StarkfinTheme.surface
            }
            .failure {
                StarkfinTheme.surface
            }
            // `ImageView` keeps its sources from init: rebuild it if the details change.
            .id(details.posterPath)
            .aspectRatio(contentMode: .fill)
            .frame(width: Layout.posterWidth, height: Layout.posterWidth * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.largeRadius, style: .continuous))
            .accessibilityHidden(true)
    }

    /// `w1280` (A10X: display size, never the original).
    private var backdropSources: [ImageSource] {
        [TMDBImage.url(path: details.backdropPath, size: .backdrop)]
            .compactMap(\.self)
            .map { ImageSource(url: $0) }
    }
}
