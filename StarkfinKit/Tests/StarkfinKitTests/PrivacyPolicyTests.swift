//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit
import Testing

struct PrivacyPolicyTests {

    @Test
    func `the policy link is the website's privacy page, with its trailing slash (NER-1077)`() {
        #expect(StarkfinPrivacyPolicy.urlString == "https://starkfin.app/privacy/")
        #expect(StarkfinPrivacyPolicy.url.absoluteString == StarkfinPrivacyPolicy.urlString)
        #expect(StarkfinPrivacyPolicy.url.scheme == "https")
    }
}
