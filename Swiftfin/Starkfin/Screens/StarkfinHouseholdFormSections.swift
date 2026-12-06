//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdProfileForm.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// The Libraries section, as on the Apple TV (`Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdProfileForm.swift`):
/// All (follows the main account's, including later ones) or a choice.
struct StarkfinHouseholdLibrariesSection: View {

    @Binding
    var libraries: LibraryChoice

    let libraryList: [HomesteadLibrary]
    let mainName: String
    let isEnabled: Bool

    var body: some View {
        Section {
            Toggle("All libraries", isOn: Binding(
                get: { libraries == .all },
                set: { libraries = $0 ? .all : .only(Set(libraryList.map(\.id))) }
            ))

            if libraries != .all {
                ForEach(libraryList) { library in
                    Toggle(library.name, isOn: Binding(
                        get: { libraries.includes(library.id) },
                        set: { _ in
                            libraries = HouseholdFormRules.toggling(library.id, in: libraries, libraries: libraryList)
                        }
                    ))
                }
            }
        } header: {
            Text("Libraries")
        } footer: {
            Text("All follows \(mainName)'s libraries, including ones added later.")
        }
        .disabled(!isEnabled)
    }
}

/// The Age limit section, as on the Apple TV (`HouseholdFormRules.ratingOptions`): Up to G, PG and PG-13, then the
/// server's ratings above 13, then No limit, never above the main account's own limit. The footer says that limits
/// below R18 also hide anything without a rating (owner, 16 Nov).
struct StarkfinHouseholdAgeLimitSection: View {

    @Binding
    var rating: Int?

    let options: [RatingOption]
    let mainName: String
    let isEnabled: Bool

    var body: some View {
        Section {
            Picker("Age limit", selection: $rating) {
                // A stored limit that isn't an option still shows, as "Up to age N" (household plan D10).
                if !options.contains(where: { $0.score == rating }) {
                    Text(HouseholdFormRules.ratingTitle(for: rating, in: options))
                        .tag(rating)
                }

                ForEach(options) { option in
                    Text(option.title)
                        .tag(option.score)
                }
            }
            .disabled(!isEnabled)
        } header: {
            Text("Age limit")
        } footer: {
            Text(HouseholdCopy.ageLimitFooter(main: mainName))
        }
    }
}
