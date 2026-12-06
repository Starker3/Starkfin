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

struct SubtitleModeMarkerTests {

    @Test
    func `the marker is one true entry under Starkfin's own client`() {
        #expect(SubtitleModeMarker.client == "Starkfin")
        #expect(SubtitleModeMarker.isSet(in: ["subtitleModeSetInStarkfin": "true"]))
        #expect(!SubtitleModeMarker.isSet(in: ["subtitleModeSetInStarkfin": "false"]))
        #expect(!SubtitleModeMarker.isSet(in: [:]))
    }

    @Test
    func `setting the marker keeps every other entry`() {
        let marked = SubtitleModeMarker.marking(["homesection0": "smalllibrarytiles", "skipBackLength": "10000"])

        #expect(marked == ["homesection0": "smalllibrarytiles", "skipBackLength": "10000", "subtitleModeSetInStarkfin": "true"])
    }

    @Test
    func `a save still owed keeps the device's copy set`() {
        #expect(SubtitleModeMarker.cachedValue(afterReading: [:], savePending: true))
        #expect(!SubtitleModeMarker.cachedValue(afterReading: [:], savePending: false))
        #expect(SubtitleModeMarker.cachedValue(afterReading: ["subtitleModeSetInStarkfin": "true"], savePending: false))
    }

    @Test
    func `the server's nulls are skipped, not fatal`() {
        let json = #"""
        {"Id":"0b7e","Client":"Starkfin","CustomPrefs":{"tvhome":null,"dashboardTheme":null,"skipBackLength":"10000",
        "subtitleModeSetInStarkfin":"true"},"ScrollDirection":"Horizontal"}
        """#

        let customPrefs = SubtitleModeMarker.customPrefs(fromDisplayPreferencesJSON: Data(json.utf8))

        #expect(customPrefs == ["skipBackLength": "10000", "subtitleModeSetInStarkfin": "true"])
    }

    @Test(arguments: ["", "[]", #"{"CustomPrefs":null}"#, "not json"])
    func `a body without custom prefs reads as none`(body: String) {
        #expect(SubtitleModeMarker.customPrefs(fromDisplayPreferencesJSON: Data(body.utf8)).isEmpty)
    }
}
