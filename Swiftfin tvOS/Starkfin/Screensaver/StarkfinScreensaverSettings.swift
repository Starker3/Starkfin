//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import SwiftUI

// StarkfinKit owns the types but can't import Defaults, so the app adds the storage and display conformances.
extension ScreensaverMode: @retroactive Defaults.Serializable {}
extension ScreensaverStartAfter: @retroactive Defaults.Serializable {}
extension ScreensaverInterval: @retroactive Defaults.Serializable {}
extension ScreensaverLoop: @retroactive Defaults.Serializable {}
extension ScreensaverTurnOff: @retroactive Defaults.Serializable {}

extension ScreensaverMode: Displayable { var displayTitle: String {
    title
} }
extension ScreensaverStartAfter: Displayable { var displayTitle: String {
    title
} }
extension ScreensaverInterval: Displayable { var displayTitle: String {
    title
} }
extension ScreensaverLoop: Displayable { var displayTitle: String {
    title
} }
extension ScreensaverTurnOff: Displayable { var displayTitle: String {
    title
} }

extension Defaults.Keys {

    /// The screensaver settings belong to the Apple TV, not to a profile. Defaults observes keys by key path,
    /// so names can't contain a dot: a `starkfin.screensaver.*` name saves but never updates the page.
    static let starkfinScreensaverMode = Key<ScreensaverMode>("starkfinScreensaverMode", default: .landscapes, suite: .appSuite)
    static let starkfinScreensaverStartAfter = Key<ScreensaverStartAfter>(
        "starkfinScreensaverStartAfter",
        default: .default,
        suite: .appSuite
    )
    static let starkfinScreensaverInterval = Key<ScreensaverInterval>(
        "starkfinScreensaverInterval",
        default: .default,
        suite: .appSuite
    )
    static let starkfinScreensaverLoop = Key<ScreensaverLoop>("starkfinScreensaverLoop", default: .default, suite: .appSuite)
    static let starkfinScreensaverClock = Key<Bool>("starkfinScreensaverClock", default: true, suite: .appSuite)
    static let starkfinScreensaverCaptions = Key<Bool>("starkfinScreensaverCaptions", default: true, suite: .appSuite)
    /// Mode raw value to Motion on/off. A missing mode uses `ScreensaverRules.defaultMotion`.
    static let starkfinScreensaverMotion = Key<[String: Bool]>("starkfinScreensaverMotion", default: [:], suite: .appSuite)
    static let starkfinScreensaverTurnOff = Key<ScreensaverTurnOff>(
        "starkfinScreensaverTurnOff",
        default: .default,
        suite: .appSuite
    )
}

func starkfinScreensaverMotion(for mode: ScreensaverMode) -> Bool {
    Defaults[.starkfinScreensaverMotion][mode.rawValue] ?? ScreensaverRules.defaultMotion(for: mode)
}

/// Settings > Screensaver. Rows that don't apply to the chosen mode are hidden.
struct StarkfinScreensaverSettingsView: View {

    @Default(.starkfinScreensaverMode)
    private var mode
    @Default(.starkfinScreensaverStartAfter)
    private var startAfter
    @Default(.starkfinScreensaverInterval)
    private var interval
    @Default(.starkfinScreensaverLoop)
    private var loop
    @Default(.starkfinScreensaverClock)
    private var showClock
    @Default(.starkfinScreensaverCaptions)
    private var captions
    @Default(.starkfinScreensaverMotion)
    private var motionByMode
    @Default(.starkfinScreensaverTurnOff)
    private var turnOff

    private var motion: Binding<Bool> {
        Binding(
            get: { motionByMode[mode.rawValue] ?? ScreensaverRules.defaultMotion(for: mode) },
            set: { motionByMode[mode.rawValue] = $0 }
        )
    }

    var body: some View {
        Form(image: .formLogo) {
            Section {
                ListRowMenu("Screensaver", selection: $mode)

                if mode != .off {
                    ListRowMenu("Start after", selection: $startAfter)

                    if mode != .clock, mode != .logo {
                        ListRowMenu("Change photo every", selection: $interval)
                    }

                    if mode == .logo {
                        ListRowMenu("Play the animation", selection: $loop)
                    }

                    if mode != .clock {
                        Toggle("Show clock", isOn: $showClock)
                        Toggle("Motion", isOn: motion)
                    }

                    if mode != .clock, mode != .logo {
                        Toggle("Captions", isOn: $captions)
                    }
                }
            } footer: {
                if mode != .off {
                    Text("Starts when nothing is pressed for a while. Never while a video plays.")
                }
            }

            if mode != .off {
                Section {
                    ListRowMenu("Hand over after", selection: $turnOff)
                } footer: {
                    if turnOff == .never {
                        Text("The Apple TV won't sleep by itself while the screensaver shows.")
                    } else {
                        Text("Then the Apple TV's own screensaver takes over, after the delay set in the Apple TV's settings.")
                    }
                }

                Section {
                    Button("Preview") {
                        StarkfinScreensaverController.shared.preview()
                    }
                }
            }
        }
        .navigationTitle("Screensaver")
    }
}

extension NavigationRoute {

    static var starkfinScreensaver: NavigationRoute {
        NavigationRoute(id: "starkfinScreensaver") {
            StarkfinScreensaverSettingsView()
        }
    }
}

/// Settings row that opens the Screensaver page, showing the chosen mode.
struct StarkfinScreensaverSettingsSection: View {

    @Router
    private var router

    @Default(.starkfinScreensaverMode)
    private var mode

    var body: some View {
        Section {
            ChevronButton("Screensaver", content: mode.title) {
                router.route(to: .starkfinScreensaver)
            }
        }
    }
}
