//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct BluetoothResumeTests {

    @Test
    func `TV speakers and HDMI never wait`() {
        #expect(BluetoothResume.wait(pausedFor: .seconds(600), isBluetooth: false) == nil)
    }

    @Test
    func `a short pause on Bluetooth resumes at once`() {
        #expect(BluetoothResume.wait(pausedFor: .seconds(2), isBluetooth: true) == nil)
    }

    @Test
    func `a longer pause on Bluetooth wakes the headphones first`() {
        #expect(BluetoothResume.wait(pausedFor: .seconds(3), isBluetooth: true) == BluetoothResume.wakeDuration)
        #expect(BluetoothResume.wait(pausedFor: .seconds(600), isBluetooth: true) == BluetoothResume.wakeDuration)
    }

    @Test
    func `no wait when playback wasn't paused`() {
        #expect(BluetoothResume.wait(pausedFor: nil, isBluetooth: true) == nil)
    }
}
