//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import SwiftUI
@_spi(Advanced) import SwiftUIIntrospect
import UIKit

extension View {

    /// Keeps the navigation bar while Search's field is active, on iPad only (NER-990). The iPad's tab bar sits in
    /// the navigation bar, and the field (a drawer under the title, `SearchView`) hid it with the title while active,
    /// so leaving the results for another tab meant clearing the text first. An iPhone's tab bar is at the bottom, so
    /// it keeps the system's behaviour there.
    func starkfinKeepsTabBarWhileSearching() -> some View {
        introspect(.viewController, on: .iOS(.v18...)) { controller in
            guard UIDevice.isPad else { return }

            // The field is the hosting controller's; walk up in case introspection hands over a child.
            var current: UIViewController? = controller
            while let candidate = current {
                if let searchController = candidate.navigationItem.searchController {
                    if searchController.hidesNavigationBarDuringPresentation {
                        searchController.hidesNavigationBarDuringPresentation = false
                    }
                    return
                }
                current = candidate.parent
            }
        }
    }
}
