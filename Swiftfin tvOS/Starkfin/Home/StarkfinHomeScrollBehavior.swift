//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI

/// Home's scroll target rule: focus moves in the first row leave Home at the top, hero fully shown.
///
/// tvOS asks this for every focus-driven scroll, so the focus engine's short scroll for the first
/// row's bottom margin never starts (no scroll-then-scroll-back). See `HeroSelection.restingOffset`.
struct StarkfinHomeScrollBehavior: ScrollTargetBehavior {

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard context.axes.contains(.vertical) else { return }

        let resting = HeroSelection.restingOffset(
            proposed: target.rect.minY,
            viewportHeight: context.containerSize.height
        )

        if resting != target.rect.minY {
            target.rect.origin.y = resting
        }
    }
}
