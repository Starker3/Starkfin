//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

@MainActor
final class NavigationCoordinator: ObservableObject {

    struct PresentedRoute: Identifiable {

        let route: NavigationRoute
        let coordinator: NavigationCoordinator

        var id: String {
            route.id
        }
    }

    @Published
    var path: [NavigationRoute] = []

    @Published
    var presentedSheet: PresentedRoute?
    @Published
    var presentedFullScreen: PresentedRoute?

    #if os(tvOS)
    /// Starkfin: a tab's coordinator pushes `.push` routes onto its own `NavigationStack` instead of
    /// presenting them full screen, so pushed pages stay inside the `TabView` and Left can open the sidebar.
    var pushesInStack = false

    /// Starkfin: presents this tab's sheet and full-screen routes (the player, media info) from above the
    /// `TabView`. A `fullScreenCover` on the tab's stack waits while a page is pushed, and one per pushed page
    /// could present the player twice. A tab that doesn't push in its stack (Settings) presents all its pages
    /// from it, so a player can replace them: one presented inside the `TabView` would block it.
    weak var starkfinPresenter: NavigationCoordinator?
    #endif

    func push(
        _ route: NavigationRoute
    ) {
        #if os(tvOS)
        if let presentedCoordinator = presentedFullScreen?.coordinator ?? presentedSheet?.coordinator {
            presentedCoordinator.push(route)
            return
        }

        if let starkfinPresenter {
            let isPresenting = starkfinPresenter.presentedFullScreen != nil || starkfinPresenter.presentedSheet != nil
            if pushesInStack, case .push = route.transitionStyle, !isPresenting {
                path.append(route)
            } else {
                starkfinPresenter.push(route)
            }
            return
        }

        if pushesInStack, case .push = route.transitionStyle {
            path.append(route)
            return
        }

        switch route.transitionStyle {
        case .push, .sheet:
            presentedSheet = .init(
                route: route,
                coordinator: .init()
            )

        case .fullscreen:
            presentedFullScreen = .init(
                route: route,
                coordinator: .init()
            )
        }
        #else
        switch route.transitionStyle {
        case .push:
            path.append(route)

        case .sheet:
            presentedSheet = .init(
                route: route,
                coordinator: .init()
            )

        case .fullscreen:
            withAnimation {
                presentedFullScreen = .init(
                    route: route,
                    coordinator: .init()
                )
            }
        }
        #endif
    }
}
