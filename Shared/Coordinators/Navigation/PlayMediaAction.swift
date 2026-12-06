//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI

// TODO: will need additional logic for:
//       - audio playback
//       - remote playback control

@MainActor
struct PlayMediaAction {

    let present: @MainActor (NavigationRoute) -> Void

    #if os(iOS)
    /// Starkfin for iOS: the TV companion, set by `PlayMedia` (a Play chosen in the app). Connected, the Play goes to
    /// the TV instead (part 4 spec §1, plan ruling P1). A PlayNow sent to this phone (`UserSessionManager+SocketCommands`)
    /// leaves it `nil`, so that plays here.
    var starkfinCompanion: StarkfinCompanionStore?
    #endif

    func callAsFunction(intent: PlaybackIntent) {
        guard let userSession = Container.shared.currentUserSession() else { return }

        #if os(iOS)
        // Starkfin for iOS: the one switch in the play path (part 4 spec §3).
        if starkfinCompanion?.playOnConnectedTV(intent) == true {
            return
        }
        #endif

        #if os(tvOS)
        // Starkfin: the screensaver is the top modal; close it first, or the player's cover can't be presented (NER-933).
        StarkfinScreensaverController.shared.hide()
        #endif

        let session = Container.shared.mediaPlayerManager().play(
            intent: intent,
            userSession: userSession
        )

        present(.videoPlayer(session: session))
    }
}

@propertyWrapper
@MainActor
struct PlayMedia: DynamicProperty {

    @Router
    private var router

    #if os(iOS)
    /// Starkfin for iOS: so a Play chosen in the app goes to the connected TV (part 4 spec §1).
    @Environment(\.starkfinCompanion)
    private var starkfinCompanion
    #endif

    var wrappedValue: PlayMediaAction {
        #if os(iOS)
        PlayMediaAction(present: { router.route(to: $0) }, starkfinCompanion: starkfinCompanion)
        #else
        PlayMediaAction { router.route(to: $0) }
        #endif
    }
}
