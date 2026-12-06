//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension NavigationRoute {

    static var connectToServer: NavigationRoute {
        NavigationRoute(
            id: "connectToServer",
            style: .sheet
        ) {
            #if os(iOS)
            // Starkfin for iOS: the Starkfin look with Swiftfin's behaviour (iOS foundation spec 3).
            StarkfinConnectToServerView()
            #else
            ConnectToServerView()
            #endif
        }
    }

    static func quickConnect(client: JellyfinClient, action: @escaping (String) async -> Void) -> NavigationRoute {
        NavigationRoute(
            id: "quickConnectView",
            style: .sheet
        ) {
            QuickConnectView(client: client, action: action)
        }
    }

    #if os(iOS)
    // TODO: rename to `localUserAccessPolicy`
    static func userSecurity(pinHint: Binding<String>, accessPolicy: Binding<LocalUserAccessPolicy>) -> NavigationRoute {
        NavigationRoute(
            id: "userSecurity",
            style: .sheet
        ) {
            LocalUserAccessPolicyView(
                pinHint: pinHint,
                accessPolicy: accessPolicy
            )
        }
    }
    #endif

    static func userSignIn(server: ServerState) -> NavigationRoute {
        NavigationRoute(
            id: "userSignIn",
            style: .sheet
        ) {
            #if os(iOS)
            // Starkfin for iOS: the Starkfin sign-in, with its own PIN prompt (iOS foundation spec 3).
            StarkfinPinHost {
                StarkfinUserSignInView(server: server)
            }
            #else
            WithLocalUserAuthentication {
                UserSignInView(server: server)
            }
            #endif
        }
    }
}
