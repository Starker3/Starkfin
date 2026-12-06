//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Views/SettingsView/SettingsView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Defaults
import SwiftUI

/// Switch user in its own section, in the look of a Full profile's Settings (`SettingsView`, its Switch user
/// section): Swiftfin's large, filled, full-width button in the profile's accent colour. A Restricted profile's
/// Settings uses it, so Switch user looks the same whatever the profile's type (NER-979). `SettingsView` compiles for
/// tvOS too and keeps its own copy of the look: change both together.
struct StarkfinSwitchUserSection: View {

    @Default(.userAccentColor)
    private var accentColor

    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    var body: some View {
        Section {
            Button(action: action) {
                Text(L10n.switchUser)
                    .frame(maxWidth: .infinity)
                    // Otherwise non-Liquid Glass only uses text height
                    .if(!UIDevice.supportsLiquidGlass) { button in
                        button
                            .frame(maxHeight: .infinity)
                    }
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(accentColor)
            .controlSize(.large)
        }
    }
}
