//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinCast
import Testing

@Suite("Cast message format")
struct CastFrameTests {

    /// source "a", destination "b", namespace "c", string payload "d", as protobuf with its 4-byte length.
    static let knownFrame: [UInt8] = [
        0x00, 0x00, 0x00, 0x10,
        0x08, 0x00,
        0x12, 0x01, 0x61,
        0x1A, 0x01, 0x62,
        0x22, 0x01, 0x63,
        0x28, 0x00,
        0x32, 0x01, 0x64,
    ]

    static let knownMessage = CastMessage(sourceID: "a", destinationID: "b", namespace: "c", payload: .string("d"))

    @Test
    func `Encoding matches the protobuf bytes a Chromecast expects`() {
        #expect([UInt8](CastFrame.encode(Self.knownMessage)) == Self.knownFrame)
    }

    @Test
    func `Known bytes decode to the message`() throws {
        var decoder = CastFrameDecoder()
        #expect(try decoder.append(Data(Self.knownFrame)) == [Self.knownMessage])
    }

    @Test(arguments: [
        CastMessage.Payload.string(#"{"type":"PING","note":"héllo"}"#),
        .binary(Data([0, 1, 2, 255])),
    ])
    func `String and binary payloads come back unchanged`(payload: CastMessage.Payload) throws {
        let message = CastMessage(
            sourceID: "sender-1",
            destinationID: "receiver-0",
            namespace: "urn:x-cast:com.google.cast.tp.heartbeat",
            payload: payload
        )
        var decoder = CastFrameDecoder()
        #expect(try decoder.append(CastFrame.encode(message)) == [message])
    }

    @Test
    func `A long payload uses a multi-byte length and still round-trips`() throws {
        let message = CastMessage(sourceID: "s", destinationID: "d", namespace: "n", payload: .string(String(repeating: "x", count: 5000)))
        var decoder = CastFrameDecoder()
        #expect(try decoder.append(CastFrame.encode(message)) == [message])
    }

    @Test
    func `A frame split across reads comes out once, when its last byte arrives`() throws {
        var decoder = CastFrameDecoder()
        for byte in Self.knownFrame.dropLast() {
            #expect(try decoder.append(Data([byte])).isEmpty)
        }
        #expect(try decoder.append(Data([#require(Self.knownFrame.last)])) == [Self.knownMessage])
    }

    @Test
    func `Two frames in one read come out as two messages, in order`() throws {
        let second = CastMessage(sourceID: "x", destinationID: "y", namespace: "z", payload: .string("{}"))
        var decoder = CastFrameDecoder()
        let messages = try decoder.append(CastFrame.encode(Self.knownMessage) + CastFrame.encode(second))
        #expect(messages == [Self.knownMessage, second])
    }

    @Test
    func `Unknown fields are skipped`() throws {
        // field 9, varint 1 (0x48 0x01) appended: length 0x12.
        var bytes = Self.knownFrame
        bytes[3] = 0x12
        bytes += [0x48, 0x01]
        var decoder = CastFrameDecoder()
        #expect(try decoder.append(Data(bytes)) == [Self.knownMessage])
    }

    @Test
    func `A length over 64 KiB is refused`() {
        var decoder = CastFrameDecoder()
        #expect(throws: CastFrameError.tooLarge(65537)) {
            try decoder.append(Data([0x00, 0x01, 0x00, 0x01]))
        }
    }

    @Test(arguments: [
        [UInt8]([0x08] + Array(repeating: 0xFF, count: 11)), // a varint that never ends
        [0x12, 0x05, 0x61], // a string longer than the body
        [0x12, 0x01, 0x61, 0x1A, 0x01, 0x62], // no namespace
        [0x12, 0x01, 0xFF, 0x1A, 0x01, 0x62, 0x22, 0x01, 0x63], // source isn't UTF-8
        [0x0B], // wire type 3 (groups) isn't allowed
    ])
    func `Malformed bodies are refused, not crashed on`(body: [UInt8]) {
        let length = UInt8(body.count)
        var decoder = CastFrameDecoder()
        #expect(throws: CastFrameError.malformed) {
            try decoder.append(Data([0, 0, 0, length] + body))
        }
    }
}
