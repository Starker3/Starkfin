//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Shown once to each profile while no profile on the TV is Full (profile types spec, no admin to
/// migrate): how to set one up from Who's Watching.
struct StarkfinNoFullProfileView: View {

    @FocusState
    private var isOKFocused: Bool

    let user: UserState
    let server: ServerState
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 56) {
            VStack(spacing: 24) {
                StarkfinAvatar(user: user, server: server, size: 160)

                Text(ProfileTypeRules.noFullProfileTitle)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundStyle(StarkfinTheme.text)
            }

            Text(.init(ProfileTypeRules.noFullProfileNotice))
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(StarkfinTheme.text)
                .frame(maxWidth: 1100)

            Button {
                onDismiss()
            } label: {
                Label("OK", systemImage: "checkmark")
            }
            .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isOKFocused, isProminent: true))
            .focused($isOKFocused)
            .buttonStyle(StarkfinPressableButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
    }
}
