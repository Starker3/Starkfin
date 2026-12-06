//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import SwiftUI

struct UserSessionRootView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    var body: some View {
        ZStack {
            switch userSessionManager.state {
            case .initial:
                ProgressView()

            case .signedOut:
                NavigationInjectionView(coordinator: .init()) {
                    #if os(tvOS)
                    StarkfinWhosWatchingView()
                    #else
                    // Starkfin for iOS: Who's Watching is the one way in (iOS foundation spec 3).
                    StarkfinWhosWatchingView()
                    #endif
                }

            case .signedIn:
                PosterPreferencesEnvironment {
                    #if os(tvOS)
                    StarkfinRootView()
                    #else
                    // Starkfin for iOS: a new profile's type step and the no-Full notice, then Swiftfin's tabs.
                    StarkfinSignedInRoot()
                    #endif
                }
                .id(userSessionManager.currentSession.map(ObjectIdentifier.init))
            }
        }
        .animation(.linear(duration: 0.1), value: userSessionManager.state)
        .task {
            await userSessionManager.start()
        }
        .onOpenURL { url in
            guard let authenticationAction else { return }

            Task {
                await userSessionManager.handleOpenURL(
                    url,
                    authenticationAction: authenticationAction
                )
            }
        }
        #if os(tvOS)
        // Starkfin: the profile lock's notice when it refuses a play link (NER-935).
        .starkfinProfileLockNotices()
        // Starkfin: a phone's request to switch this TV's profile asks its PINs with the root's prompts (NER-1026).
        .starkfinTVSwitchRequests()
        #elseif os(iOS)
        // Starkfin for iOS: the same notices, and the household notices, as toasts, shown by an overlay here
        // (final fix round B5).
        .starkfinProfileLockNotices()
        .starkfinRootToasts()
        #endif
    }
}

private struct PosterPreferencesEnvironment<Content: View>: View {

    @Default(.Customization.Poster.configuration)
    private var posterConfiguration

    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .environment(\.posterConfiguration, posterConfiguration)
    }
}
