//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import SwiftUI

/// Settings > "Open straight into {profile}" (NER-956; iOS foundation spec 2), for the signed-in profile on this
/// device. Off by default; one profile per device. It asks for PINs, so it's only shown inside a `StarkfinPinHost`
/// (Settings, plan ruling R11).
struct StarkfinOpenStraightIntoSection: View {

    @Default(.starkfinOpenStraightInto)
    private var setting

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @Injected(\.currentUserSession)
    private var userSession

    @State
    private var error: Error?
    @State
    private var isChanging = false

    var body: some View {
        if let user = userSession?.user {
            Section {
                Toggle(OpenStraightIntoRules.title(name: user.username), isOn: Binding(
                    get: { OpenStraightIntoRules.isOn(setting, for: user.id) },
                    set: { change($0, for: user) }
                ))
                .disabled(isChanging)
            } footer: {
                Text(OpenStraightIntoRules.footer(device: StarkfinDevice.name))
            }
            .errorMessage($error)
            .onAppear {
                StarkfinOpenStraightInto.revalidate()
            }
        }
    }

    private func change(_ isOn: Bool, for user: UserState) {
        // Turning it off asks for nothing (plan ruling R4).
        guard isOn else {
            StarkfinOpenStraightInto.turnOff()
            return
        }
        guard !isChanging else { return }

        isChanging = true

        Task { @MainActor in
            defer { isChanging = false }

            do {
                try await StarkfinOpenStraightInto.turnOn(for: user, authenticationAction: authenticationAction)
                UIDevice.feedback(.success)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }
}
