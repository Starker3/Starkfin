//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI
import TVServices

/// What the Apple TV Top Shelf shows while Starkfin is highlighted in the top row of the Home screen.
/// The "Starkfin TopShelf" extension reads the choice; keep the raw values in step with its `ContentProvider`.
enum StarkfinTopShelfStyle: String, CaseIterable, Identifiable {

    /// The still Top Shelf image from the asset catalog.
    case still
    /// The looping space scene bundled with the extension.
    case animation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .still: "No animation"
        case .animation: "Animation"
        }
    }
}

/// The Top Shelf choice lives in an app group shared with the extension. Its id is in both Info.plists
/// (`StarkfinAppGroup`), built from the bundle id so it is the same on every developer's machine.
enum StarkfinTopShelf {

    static let styleKey = "topShelfStyle"

    /// Nil when the app group isn't available (an unsigned simulator build), so Settings hides the choice.
    static let sharedDefaults: UserDefaults? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StarkfinAppGroup") as? String,
              !group.isEmpty,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        else { return nil }
        return UserDefaults(suiteName: group)
    }()

    static var style: StarkfinTopShelfStyle {
        get {
            sharedDefaults?.string(forKey: styleKey).flatMap(StarkfinTopShelfStyle.init(rawValue:)) ?? .animation
        }
        set {
            sharedDefaults?.set(newValue.rawValue, forKey: styleKey)
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }
}

/// Settings > Top Shelf, seen by Full profiles: the choice applies to the whole TV.
struct StarkfinTopShelfSettingsSection: View {

    @State
    private var style = StarkfinTopShelf.style

    var body: some View {
        if StarkfinTopShelf.sharedDefaults != nil {
            Section {
                Picker("Top Shelf", selection: $style) {
                    ForEach(StarkfinTopShelfStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
            } header: {
                Text("Top Shelf")
            } footer: {
                Text(
                    "What the Apple TV Home screen shows above the app row while Starkfin is highlighted. A change can take a few seconds to appear."
                )
            }
            .onChange(of: style) { _, newValue in
                StarkfinTopShelf.style = newValue
            }
        }
    }
}
