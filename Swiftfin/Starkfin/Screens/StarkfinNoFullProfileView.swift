//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Shown once to a profile while no profile on this device is Full (`ProfileTypeRules.showsNoFullProfileNotice`),
/// as on the Apple TV (`Swiftfin tvOS/Starkfin/Profiles/StarkfinNoFullProfileView.swift`).
struct StarkfinNoFullProfileView: View {

    let user: UserState
    let server: ServerState
    let onDismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 16) {
                    StarkfinAvatar(user: user, server: server, size: 96)

                    Text(ProfileTypeRules.noFullProfileTitle)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(StarkfinTheme.text)
                }

                Text(.init(StarkfinDevice.wording(ProfileTypeRules.noFullProfileNotice)))
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StarkfinTheme.text)

                Button {
                    onDismiss()
                } label: {
                    Label("OK", systemImage: "checkmark")
                }
                .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
            }
            .padding(24)
            .padding(.top, 48)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .starkfinBackground()
    }
}
