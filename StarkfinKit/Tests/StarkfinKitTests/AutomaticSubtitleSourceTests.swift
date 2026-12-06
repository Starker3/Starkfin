//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct AutomaticSubtitleSourceTests {

    @Test(arguments: [true, false])
    func `a mode set in Starkfin decides, whichever audio plays`(chosenAudioIsServerDefault: Bool) {
        let source = AutomaticSubtitleSource.choose(
            modeSetInStarkfin: true,
            accountKnown: true,
            chosenAudioIsServerDefault: chosenAudioIsServerDefault
        )

        #expect(source == .account)
    }

    @Test
    func `cases a and b: without the marker, the server's audio keeps today's Apple path`() {
        let source = AutomaticSubtitleSource.choose(modeSetInStarkfin: false, accountKnown: true, chosenAudioIsServerDefault: true)

        #expect(source == .appleSetting)
    }

    @Test
    func `case c: without the marker, other audio gets the account's rule under Automatic`() {
        let source = AutomaticSubtitleSource.choose(modeSetInStarkfin: false, accountKnown: true, chosenAudioIsServerDefault: false)

        #expect(source == .appleSettingWithAccountRule)
    }

    @Test(arguments: [true, false])
    func `without the account's settings, Apple's setting decides as before`(modeSetInStarkfin: Bool) {
        let source = AutomaticSubtitleSource.choose(
            modeSetInStarkfin: modeSetInStarkfin,
            accountKnown: false,
            chosenAudioIsServerDefault: false
        )

        #expect(source == .appleSetting)
    }
}
