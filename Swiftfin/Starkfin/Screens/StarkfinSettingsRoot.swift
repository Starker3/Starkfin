//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import SwiftUI

/// Settings on iOS: the `.settings` sheet's content. It has its own PIN prompt (a sheet can't use the app root's),
/// and the PIN grace in Settings (owner, 16 Nov) lasts while it's open. Pages pushed inside it keep it open;
/// closing the sheet ends every grace, as leaving Settings does on the Apple TV.
struct StarkfinSettingsRoot: View {

    /// Lives as long as the sheet: a navigation stack keeps its root while pages are pushed, so only closing
    /// Settings ends it.
    private final class SettingsPresence: ObservableObject {

        init() {
            StarkfinPinGrace.setSettingsOpen(true)
        }

        deinit {
            StarkfinPinGrace.setSettingsOpen(false)
        }
    }

    @StateObject
    private var presence = SettingsPresence()

    @Injected(\.currentUserSession)
    private var userSession

    var body: some View {
        // Read, so the presence is made as Settings opens.
        let _ = presence

        StarkfinPinHost {
            // The app's toasts: the app root's are under this sheet, so "PIN to leave is now off …" went unseen
            // (NER-952). Pages pushed inside it cover this overlay, so those that post notices have their own.
            StarkfinPageToasts {
                // A Full profile's Settings, with its own settings in it; a Restricted profile's own settings only,
                // as on the Apple TV (`TabItem.starkfinSettings`).
                if userSession?.user.starkfinProfileType?.hasAppSettings ?? false {
                    SettingsView()
                } else {
                    StarkfinRestrictedSettingsView()
                }
            }
        }
    }
}
