//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

@main
struct SwiftfinApp: App {

    init() {
        #if DEBUG
        // Starkfin: QA only. `-StarkfinQASeerrStub YES` answers Seerr's proxy calls from canned replies, before any
        // session is made (NER-986).
        StarkfinSeerrQAStub.installIfAsked()
        #endif

        Self.configure()
        // Starkfin: device load for the playback stall notice (NER-887).
        StarkfinDeviceLoadMonitor.shared.start()
        // Starkfin: the screensaver's idle check (NER-933).
        StarkfinScreensaverController.shared.start()

        UINavigationBar.appearance().titleTextAttributes = [.foregroundColor: UIColor.label]
    }

    var body: some Scene {
        WindowGroup {
            OverlayToastView {
                WithLocalUserAuthentication {
                    RootView()
                }
            }
        }
    }
}
