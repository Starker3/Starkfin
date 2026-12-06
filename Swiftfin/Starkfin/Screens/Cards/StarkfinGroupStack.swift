//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Components/ContentGroupVStack.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import SwiftUI

/// A Starkfin page's groups on iOS, in place of upstream's `ContentGroupVStack` (plan ruling R1): rows
/// (`StarkfinRowRepresentable`) as Starkfin rows, which show themselves once they have items or have failed; every
/// other group (the hero, the genre rows, the detail page's parts) with its own body, once resolved.
struct StarkfinGroupStack: View {

    /// The space between rows.
    static let spacing: CGFloat = 24

    let groups: [any ContentGroup]
    let resolvedIDs: Set<String>

    init(groups: [any ContentGroup], resolvedIDs: Set<String>) {
        self.groups = groups
        self.resolvedIDs = resolvedIDs
    }

    /// Groups that are all resolved, such as Search's.
    init(groups: [any ContentGroup]) {
        self.init(groups: groups, resolvedIDs: Set(groups.map(\.id)))
    }

    private func makeGroupBody(_ group: some ContentGroup) -> some View {
        group.body(with: group.viewModel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            ForEach(groups, id: \.id) { group in
                if let row = group as? any StarkfinRowRepresentable {
                    row.starkfinRow
                } else if resolvedIDs.contains(group.id) {
                    makeGroupBody(group)
                        .eraseToAnyView()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
