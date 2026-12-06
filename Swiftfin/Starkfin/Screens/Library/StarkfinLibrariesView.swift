//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Shell/StarkfinTabView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import SwiftUI

@MainActor
extension NavigationRoute {

    /// A library from the Libraries list: the page its Apple TV sidebar tab shows (`StarkfinLibrary.tabItem`).
    static func starkfinLibrary(_ library: StarkfinLibrary) -> NavigationRoute {
        NavigationRoute(id: "starkfin-library-\(library.id)") {
            library.tabItem.content
        }
    }
}

/// The Libraries tab on iOS (part 2 spec §1): the libraries the Apple TV's sidebar lists, in server order
/// (`StarkfinLibrary.load`). A movie, show, home video, music video or folder library opens the Starkfin library page;
/// Collections and Live TV open Swiftfin's pages, as on the Apple TV. If the list can't load, or there's no library,
/// Swiftfin's Media page shows instead, as the Apple TV falls back.
struct StarkfinLibrariesView: View {

    @Injected(\.currentUserSession)
    private var userSession

    @Router
    private var router

    @State
    private var libraries: [StarkfinLibrary]?
    @State
    private var hasFailed = false

    private func load() async {
        if let result = await StarkfinLibrary.load(for: userSession) {
            libraries = result
            hasFailed = false
        } else if libraries == nil {
            hasFailed = true
        }
    }

    private func list(_ libraries: [StarkfinLibrary]) -> some View {
        List(libraries) { library in
            Button {
                router.route(to: .starkfinLibrary(library))
            } label: {
                Label(library.summary.name, systemImage: SidebarLibraries.systemImage(for: library.summary.collectionType))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(StarkfinTheme.text)
            }
            .listRowBackground(StarkfinTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .refreshable {
            await load()
        }
    }

    var body: some View {
        Group {
            if hasFailed || libraries?.isEmpty == true {
                PagingLibraryView(library: UserViewLibrary())
            } else if let libraries {
                list(libraries)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .starkfinBackground()
        .navigationTitle(L10n.libraries)
        .task {
            await load()
        }
    }
}
