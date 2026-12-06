//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// StarkfinKit's sentences were written for the Apple TV. On another device, "this Apple TV" and "this TV" name
/// that device instead (iOS foundation plan, ruling R7). The sentences themselves don't change, so the Apple TV
/// shows them as before.
public enum DeviceWording {

    /// `device` is "iPhone", "iPad" or "Apple TV".
    public static func adapt(_ text: String, device: String) -> String {
        guard let phrase = try? Regex(#"\b(this|a locked) (?:Apple )?TV\b(?! (?:shows?|series|episodes?)\b)"#) else { return text }

        return text.replacing(phrase) { match in "\(match.output[1].substring ?? "this") \(device)" }
    }
}
