//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import UIKit

/// This device, as Starkfin's copy names it (iOS foundation plan, ruling R7).
enum StarkfinDevice {

    /// "iPhone" or "iPad".
    static var name: String {
        UIDevice.isPad ? "iPad" : "iPhone"
    }

    /// A StarkfinKit sentence written for the Apple TV, naming this device instead (`DeviceWording`).
    static func wording(_ text: String) -> String {
        DeviceWording.adapt(text, device: name)
    }
}
