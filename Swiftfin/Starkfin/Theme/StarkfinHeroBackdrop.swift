//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinDetailHero.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin tvOS/Starkfin/Home/StarkfinHeroView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import SwiftUI

/// The art a hero shows, chosen as on the Apple TV: episodes prefer their show's backdrop and logo.
@MainActor
enum StarkfinHeroArt {

    /// 1280 points, as on the Apple TV: enough for a phone or an iPad at full width.
    static let backdropMaxWidth: CGFloat = 1280

    static func backdropSources(for item: BaseItemDto) -> [ImageSource] {
        let options = ImageSourceOptions(maxWidth: backdropMaxWidth)
        let own = item.imageSource(.backdrop, itemID: item.id, environment: options)
        let parent = item.imageSource(
            .backdrop,
            itemID: item.parentBackdropItemID,
            tag: item.parentBackdropImageTags?.first,
            environment: options
        )
        let thumb = item.imageSource(.thumb, itemID: item.id, environment: options)

        let ordered = item.type == .episode ? [parent, own, thumb] : [own, parent, thumb]
        return ordered.compactMap(\.self)
    }

    static func logoSource(for item: BaseItemDto, maxWidth: CGFloat, maxHeight: CGFloat) -> ImageSource? {
        let options = ImageSourceOptions(maxWidth: maxWidth, maxHeight: maxHeight)

        if item.type == .episode {
            return item.imageSource(
                .logo,
                itemID: item.parentLogoItemID,
                tag: item.parentLogoImageTag,
                environment: options
            )
        }

        return item.imageSource(.logo, itemID: item.id, environment: options)
    }

    /// The title a missing logo falls back to: an episode's show.
    static func title(for item: BaseItemDto) -> String {
        item.type == .episode ? item.seriesName ?? item.displayTitle : item.displayTitle
    }
}

/// A hero's backdrop: the art filling the frame it's given, fading at the bottom (and on the iPad, at the left) into
/// whatever is behind it. The fades are masks rather than the Apple TV's opaque overlays, so the art blends into the
/// page's gradient at any height without a seam (the Apple TV's overlays avoid an offscreen pass on the A10X). A
/// failed image leaves the background showing.
struct StarkfinHeroBackdrop: View {

    let sources: [ImageSource]
    /// How much of the height, from the bottom, fades out.
    var bottomFade: CGFloat = 0.25
    /// How much of the width, from the left, fades in (the iPad's hero, as on the Apple TV). Zero for none.
    var leadingFade: CGFloat = 0
    /// How much of the width, from the left, a dark scrim darkens (the Apple TV's left scrim), so text over the left of
    /// the picture always sits on a dark area, whatever the art. Zero for none.
    var leadingScrim: CGFloat = 0

    var body: some View {
        Color.clear
            .overlay {
                ImageView(sources)
                    .placeholder { _ in
                        Color.clear
                    }
                    .failure {
                        Color.clear
                    }
                    // `ImageView` keeps its sources from init; rebuild when the art changes (URLs only).
                    .id(sources.map(\.url))
                    .aspectRatio(contentMode: .fill)
            }
            .overlay {
                if leadingScrim > 0 {
                    LinearGradient(
                        stops: [
                            .init(color: StarkfinTheme.backgroundBottom.opacity(0.9), location: 0),
                            .init(color: StarkfinTheme.backgroundBottom.opacity(0), location: leadingScrim),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
            }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 1 - bottomFade),
                        .init(color: .black.opacity(0), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .mask {
                if leadingFade > 0 {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0), location: 0),
                            .init(color: .black.opacity(0.45), location: leadingFade * 0.5),
                            .init(color: .black, location: leadingFade),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                } else {
                    Color.black
                }
            }
            .accessibilityHidden(true)
    }
}

extension EnvironmentValues {

    /// The top safe area above a tab's navigation bar: the status bar and the Dynamic Island. The iPhone heroes'
    /// picture starts below it, so none of it is hidden (owner 18 Nov). A page's own safe area also counts the
    /// navigation bar, which the heroes run under, so the tab root reads this (`starkfinProvidesStatusBarInset()`).
    @Entry
    var starkfinStatusBarInset: CGFloat = 0
}

extension View {

    /// Reads the top safe area where it's applied, above the navigation bar, from the window this view is in, and
    /// hands it to the pages below as `\.starkfinStatusBarInset`. Updated with the layout, so it's right on the first
    /// draw and follows Split View and multiple windows.
    func starkfinProvidesStatusBarInset() -> some View {
        modifier(StarkfinStatusBarInsetReader())
    }
}

private struct StarkfinStatusBarInsetReader: ViewModifier {

    @State
    private var inset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.starkfinStatusBarInset, inset)
            .background {
                Color.clear
                    .ignoresSafeArea()
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.safeAreaInsets.top
                    } action: { top in
                        inset = top
                    }
                    .accessibilityHidden(true)
            }
    }
}

/// A hero's logo, or the title in bold when there's no logo (spec §1 and §3).
struct StarkfinHeroLogo: View {

    let item: BaseItemDto
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    /// The title's text style when there's no logo.
    var titleFont: Font = .title

    /// Without a logo the title is text and takes the hero's full width, up to two lines.
    @State
    private var isTitleText = false

    var body: some View {
        let source = StarkfinHeroArt.logoSource(for: item, maxWidth: maxWidth, maxHeight: maxHeight)

        // Only the logo keeps its shape: a ratio on the whole view held the title text to one line, its ideal shape, so
        // a long title or a large text size cut it off.
        ImageView(source)
            .image { (image: Image) in
                image.aspectRatio(contentMode: .fit)
            }
            .placeholder { _ in
                Color.clear
            }
            .failure {
                Text(StarkfinHeroArt.title(for: item))
                    .font(titleFont.weight(.bold))
                    .foregroundStyle(StarkfinTheme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    // The Home hero's paging scroll view measures its pages at their ideal height, a single line.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onAppear { isTitleText = true }
            }
            // The row's item can lack the logo tag the full item brings.
            .id(source)
            .onChange(of: source) { isTitleText = false }
            // A logo gets a slot of its full height, so the hero keeps its height while the logo loads.
            .frame(maxWidth: isTitleText ? .infinity : maxWidth, alignment: .bottomLeading)
            .frame(height: isTitleText ? nil : maxHeight, alignment: .bottomLeading)
            .accessibilityHidden(true)
    }
}
