//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Where Starkfin's privacy policy lives. Both apps link to it from Settings (NER-1077): iPhone and iPad open it in
/// the browser, the Apple TV shows it as a QR code beside the bundled text. The trailing slash matters: the site's
/// Worker serves `/privacy/`.
public enum StarkfinPrivacyPolicy {

    public static let urlString = "https://starkfin.app/privacy/"

    public static let url = URL(string: urlString)!
}
