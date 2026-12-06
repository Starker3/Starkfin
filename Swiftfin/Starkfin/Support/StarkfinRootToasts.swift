//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Starkfin for iOS: shows the app's toasts over the signed-in and signed-out screens (final fix round B5).
///
/// On iOS the profile lock's refused-link notice was posted and received, and `ToastProxy.present` ran, but the
/// app's own overlay (`OverlayToastView` in `SwiftfinApp`, outside `PreferencesView`'s hosting controller) never
/// showed it. This overlay shows the same `ToastProxy` inside that content, as `StarkfinPageToasts` does for
/// pages presented full screen. One toast shows, not two (simulator, 18 Nov).
private struct StarkfinRootToastsModifier: ViewModifier {

    @Toaster
    private var toaster

    func body(content: Content) -> some View {
        OverlayToastView(proxy: toaster) {
            content
        }
    }
}

extension View {

    /// Shows the app's toasts over this view. Applied once, at the signed-in/signed-out root.
    func starkfinRootToasts() -> some View {
        modifier(StarkfinRootToastsModifier())
    }
}
