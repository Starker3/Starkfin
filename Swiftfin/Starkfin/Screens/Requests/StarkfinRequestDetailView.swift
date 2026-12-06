//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Requests/StarkfinRequestDetailView.swift at 7c0244d7. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin/Starkfin/Screens/Detail/StarkfinDetailHero.swift at 7c0244d7. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin/Starkfin/Screens/Detail/StarkfinItemDetailView.swift at 7c0244d7. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// The request detail page on iOS (part 3 spec §3, R7): part 2's detail hero with Request where Play sits, and nothing
/// below it, as the Apple TV's page is hero-only. A movie is requested on tap; a show opens the Apple TV's one-choice
/// season picker as an action sheet (R4). After a request the button becomes the status badge; a show re-reads its
/// details, so Request stays while seasons are left. No 4K, quality or server choice (R3). Seerr errors show only after
/// a tap on Request, as an alert (spec §6).
struct StarkfinRequestDetailView: View {

    @StateObject
    private var viewModel: StarkfinRequestDetailViewModel

    @State
    private var isScrolled = false

    init(viewModel: StarkfinRequestDetailViewModel) {
        self._viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
            case .loading:
                ProgressView()

            case let .content(details):
                ScrollView {
                    StarkfinRequestHero(viewModel: viewModel, details: details)
                        .padding(.bottom, 24)
                }
                .ignoresSafeArea(edges: .top)
                .scrollIndicators(.hidden)
                // As the detail page: a solid bar once scrolled, the picture under a clear one at the top.
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > 12
                } action: { _, scrolled in
                    isScrolled = scrolled
                }
                .toolbarBackground(StarkfinTheme.backgroundTop, for: .navigationBar)
                .toolbarBackground(isScrolled ? .visible : .hidden, for: .navigationBar)
                .modifier(StarkfinScrollEdgeEffect(isHidden: true))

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
        // The title names the page for VoiceOver and the back menu; the hero shows it, so the bar doesn't.
        .navigationTitle(viewModel.details?.displayTitle ?? "")
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                StarkfinBackButton()
            }
            .starkfinOwnBackground()

            // Opposite Back (part 4 C4).
            ToolbarItem(placement: .topBarTrailing) {
                StarkfinTVButton()
            }
            .starkfinOwnBackground()
        }
    }
}

/// The request page's hero, laid out as part 2's `StarkfinDetailHeroView` (plan ruling P10): on iPhone the 16:9
/// backdrop below the status bar with the text and Request below it; on iPad the picture on the right with the text
/// column over its fade. The title is text (Seerr has no logos); the poster shows only when there's no backdrop.
struct StarkfinRequestHero: View {

    private enum Layout {
        /// iPad: as `StarkfinDetailHeroView`.
        static let wideBackdropFraction: CGFloat = 0.85
        static let wideTextFraction: CGFloat = 0.4
        static let wideLeadingFade: CGFloat = 0.55
        static let wideLeadingScrim: CGFloat = 0.75
    }

    @ScaledMetric(relativeTo: .body)
    private var wideActionsMaxWidth: CGFloat = 400

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize
    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    @Environment(\.starkfinStatusBarInset)
    private var statusBarInset

    @State
    private var isOverviewExpanded = false
    @State
    private var isChoosingSeasons = false

    @ObservedObject
    var viewModel: StarkfinRequestDetailViewModel

    let details: SeerrMediaDetails

    private var options: SeerrRequestOptions {
        SeerrRequestRules.options(mediaType: viewModel.mediaType, details: details)
    }

    private var isWide: Bool {
        horizontalSizeClass == .regular
    }

    /// `w1280` (A10X: display size, never the original).
    private var backdropSources: [ImageSource] {
        [TMDBImage.url(path: details.backdropPath, size: .backdrop)]
            .compactMap(\.self)
            .map { ImageSource(url: $0) }
    }

    private var hasBackdrop: Bool {
        backdropSources.isNotEmpty
    }

    private func title(font: Font) -> some View {
        Text(details.displayTitle)
            .font(font.weight(.bold))
            .foregroundStyle(StarkfinTheme.text)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var detailsLine: some View {
        let line = HeroMetadataFormatter.line(for: HeroMetadata(seerr: details, mediaType: viewModel.mediaType))
        if line.isNotEmpty {
            Text(line)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(StarkfinTheme.dimText)
                .lineLimit(2)
        }
    }

    /// Three lines that open when tapped, as the detail page's.
    @ViewBuilder
    private var overview: some View {
        if let overview = details.overview, overview.isNotEmpty {
            Text(overview)
                .font(isWide ? .callout : .subheadline)
                .foregroundStyle(StarkfinTheme.text)
                .lineLimit(isOverviewExpanded ? nil : 3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isOverviewExpanded.toggle()
                    }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(isOverviewExpanded ? "Shows less." : "Shows the whole overview.")
        }
    }

    private var poster: some View {
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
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
            }
            .clipShape(RoundedRectangle(cornerRadius: StarkfinTheme.cardRadius))
            .accessibilityHidden(true)
    }

    // MARK: - Request

    private var requestButton: some View {
        Button {
            requestSelected()
        } label: {
            Label(viewModel.isRequesting ? "Requesting…" : "Request", systemImage: "plus")
        }
        .labelStyle(StarkfinActionLabelStyle(shape: .pill, isProminent: true))
        .buttonStyle(StarkfinPressableButtonStyle())
        .accessibilityLabel(viewModel.isRequesting ? "Requesting" : "Request")
        // On the button, so iPad shows the sheet as a popover anchored to it (spec §3).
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

    /// Movies are requested straight away; shows open the season picker first. A second tap while sending does
    /// nothing (`StarkfinRequestDetailViewModel.request` returns while `isRequesting`).
    private func requestSelected() {
        guard !viewModel.isRequesting else { return }

        switch viewModel.mediaType {
        case .movie:
            Task {
                await viewModel.request()
            }

        case .tv:
            isChoosingSeasons = true
        }
    }

    @ViewBuilder
    private var actionRow: some View {
        if options.canRequest {
            requestButton
        }

        // A title with a status shows it beside Request (NER-832).
        if let badge = options.badge {
            StarkfinStatusBadge(badge: badge, size: .regular)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let badge = viewModel.requestedBadge {
            StarkfinStatusBadge(badge: badge, size: .regular)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                // At the accessibility sizes the badge takes its own line, as the detail page's Play does.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        actionRow
                    }
                } else {
                    // Side by side when they fit; at the largest standard sizes Request and a long status ("Partially
                    // available") are wider than an iPhone, and the status takes its own line.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            actionRow
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            actionRow
                        }
                    }
                }

                // A show with no seasons to request yet: say so rather than show an empty row (NER-868 L3).
                if let note = SeerrRequestRules.note(mediaType: viewModel.mediaType, details: details) {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(StarkfinTheme.dimText)
                }
            }
        }
    }

    // MARK: - Layouts

    /// iPhone: the picture at the full width and 16:9 below the status bar (or the poster, without a backdrop), then the
    /// text and actions.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasBackdrop {
                StarkfinHeroBackdrop(sources: backdropSources, bottomFade: 0.2)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .padding(.top, statusBarInset)
                    .starkfinHeroTopReflection(sources: backdropSources, inset: statusBarInset)
            } else {
                // Below the back button.
                poster
                    .frame(width: 140)
                    .padding(.top, statusBarInset + 56)
                    .padding(.horizontal, EdgeInsets.edgePadding)
                    .padding(.bottom, 12)
            }

            VStack(alignment: .leading, spacing: 10) {
                title(font: .title)

                detailsLine

                overview

                actions
                    .padding(.top, 6)
            }
            .padding(.horizontal, EdgeInsets.edgePadding)
            .padding(.top, 4)
        }
        // Without an overview nothing else spans the width, and the scroll view centred the narrower column.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// iPad: the picture on the right at 16:9, fading in from the left, with the text column over the fade.
    private var wide: some View {
        ZStack(alignment: .bottomLeading) {
            // The picture's height, at its share of the width.
            Color.clear
                .aspectRatio(16.0 / 9.0 / Layout.wideBackdropFraction, contentMode: .fit)

            VStack(alignment: .leading, spacing: 12) {
                if !hasBackdrop {
                    poster
                        .frame(width: 200)
                }

                title(font: .largeTitle)

                detailsLine

                overview

                actions
                    .frame(maxWidth: wideActionsMaxWidth, alignment: .leading)
                    .padding(.top, 4)
            }
            .padding(.leading, EdgeInsets.edgePadding)
            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                width * Layout.wideTextFraction
            }
            .padding(.top, 60)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            StarkfinHeroBackdrop(
                sources: backdropSources,
                bottomFade: 0.3,
                leadingFade: Layout.wideLeadingFade,
                leadingScrim: Layout.wideLeadingScrim
            )
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .containerRelativeFrame(.horizontal, alignment: .trailing) { width, _ in
                width * Layout.wideBackdropFraction
            }
        }
    }

    var body: some View {
        Group {
            if isWide {
                wide
            } else {
                compact
            }
        }
        .accessibilityElement(children: .contain)
    }
}
