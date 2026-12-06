//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct OpenProfileAvatarRulesTests {

    @Test
    func `a chosen avatar shows on the profile button and in Settings (NER-992)`() throws {
        let star = try #require(BuiltInAvatar.stored("star"))

        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "star", householdName: nil) == .builtIn(star))
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "star", householdName: "Kids") == .builtIn(star))
    }

    @Test
    func `a household profile without one shows its name's initial, as on Who's Watching`() {
        // Who's Watching draws a household tile from its household name, not the account's internal name.
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "", householdName: "kids") == .initial("K"))
    }

    @Test
    func `any other profile without one shows its Jellyfin picture`() {
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "", householdName: nil) == .picture)
        // An id from a newer build that this one doesn't know is the picture, as everywhere else.
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "unknown", householdName: nil) == .picture)
    }

    @Test
    func `a household profile with an empty name falls back to its picture`() {
        #expect(OpenProfileAvatarRules.source(builtInAvatarID: "", householdName: "") == .picture)
    }
}
