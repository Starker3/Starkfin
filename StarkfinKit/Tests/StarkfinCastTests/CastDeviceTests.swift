//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Network
@testable import StarkfinCast
import Testing

@Suite("Cast discovery")
struct CastDeviceTests {

    static func endpoint(_ name: String) -> NWEndpoint {
        .service(name: name, type: "_googlecast._tcp", domain: "local.", interface: nil)
    }

    @Test
    func `A TV's TXT record gives its id, name and model`() {
        let device = CastDevice.make(
            txt: ["id": "abc123", "fn": "Living Room TV", "md": "Google TV Streamer", "ca": "463365"],
            serviceName: "Google-TV-abc123",
            endpoint: Self.endpoint("Google-TV-abc123")
        )
        #expect(device?.id == "abc123")
        #expect(device?.name == "Living Room TV")
        #expect(device?.model == "Google TV Streamer")
    }

    @Test(arguments: ["2052", "4100", "32"])
    func `A speaker or speaker group (no video output) is left out`(ca: String) {
        let device = CastDevice.make(txt: ["id": "spk", "fn": "Kitchen speaker", "ca": ca], serviceName: "s", endpoint: Self.endpoint("s"))
        #expect(device == nil)
    }

    @Test(arguments: [nil, "", "lots"])
    func `A missing or unreadable capability flag still lists the device`(ca: String?) {
        var txt = ["id": "tv1", "fn": "Den"]
        txt["ca"] = ca
        #expect(CastDevice.make(txt: txt, serviceName: "s", endpoint: Self.endpoint("s")) != nil)
    }

    @Test
    func `Without an id the device is left out`() {
        #expect(CastDevice.make(txt: ["fn": "Den"], serviceName: "s", endpoint: Self.endpoint("s")) == nil)
        #expect(CastDevice.make(txt: ["id": "", "fn": "Den"], serviceName: "s", endpoint: Self.endpoint("s")) == nil)
    }

    @Test
    func `Without a name the Bonjour service name is shown`() {
        let device = CastDevice.make(txt: ["id": "tv1", "fn": ""], serviceName: "Chromecast-tv1", endpoint: Self.endpoint("Chromecast-tv1"))
        #expect(device?.name == "Chromecast-tv1")
    }

    @Test
    func `A device seen twice is listed once, and the list is sorted by name`() {
        let den = CastDevice(id: "2", name: "Den", model: nil, endpoint: Self.endpoint("a"))
        let bedroom = CastDevice(id: "1", name: "bedroom", model: nil, endpoint: Self.endpoint("b"))
        let denAgain = CastDevice(id: "2", name: "Den", model: nil, endpoint: Self.endpoint("c"))
        #expect(CastDevice.list([den, bedroom, denAgain]).map(\.id) == ["1", "2"])
    }
}
