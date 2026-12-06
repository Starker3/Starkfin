//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One Cast message: the protobuf `CastMessage` from Chromium's `cast_channel.proto`, fields 1–7 only
/// (Cast sender spec, "Message format").
public struct CastMessage: Equatable, Sendable {

    public enum Payload: Equatable, Sendable {
        case string(String)
        case binary(Data)
    }

    public var sourceID: String
    public var destinationID: String
    public var namespace: String
    public var payload: Payload

    public init(sourceID: String, destinationID: String, namespace: String, payload: Payload) {
        self.sourceID = sourceID
        self.destinationID = destinationID
        self.namespace = namespace
        self.payload = payload
    }
}

public enum CastFrameError: Error, Equatable, Sendable {
    /// A frame's length header is over `CastFrame.maximumLength`.
    case tooLarge(Int)
    /// The bytes aren't a `CastMessage`: a bad varint, a length past the end, a missing field, or bad UTF-8.
    case malformed
}

/// A frame is a 4-byte big-endian length, then that many bytes of `CastMessage`.
enum CastFrame {

    static let maximumLength = 64 * 1024

    static func encode(_ message: CastMessage) -> Data {
        var body = Data()
        body.appendVarintField(1, 0) // protocol_version = CASTV2_1_0
        body.appendBytesField(2, Data(message.sourceID.utf8))
        body.appendBytesField(3, Data(message.destinationID.utf8))
        body.appendBytesField(4, Data(message.namespace.utf8))

        switch message.payload {
        case let .string(text):
            body.appendVarintField(5, 0)
            body.appendBytesField(6, Data(text.utf8))

        case let .binary(data):
            body.appendVarintField(5, 1)
            body.appendBytesField(7, data)
        }

        let length = UInt32(body.count)
        var frame = Data([UInt8(length >> 24 & 0xFF), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)])
        frame.append(body)
        return frame
    }

    static func decodeBody(_ body: Data) throws(CastFrameError) -> CastMessage {
        var reader = ProtoReader(bytes: [UInt8](body))
        var sourceID: String?
        var destinationID: String?
        var namespace: String?
        var payloadType: UInt64 = 0
        var text: String?
        var binary: Data?

        while !reader.isAtEnd {
            let key = try reader.varint()
            let field = key >> 3
            let wireType = key & 0x7

            switch (field, wireType) {
            case (1, 0):
                _ = try reader.varint()
            case (2, 2):
                sourceID = try reader.string()
            case (3, 2):
                destinationID = try reader.string()
            case (4, 2):
                namespace = try reader.string()
            case (5, 0):
                payloadType = try reader.varint()
            case (6, 2):
                text = try reader.string()
            case (7, 2):
                binary = try Data(reader.lengthDelimited())
            default:
                try reader.skip(wireType: wireType)
            }
        }

        guard let sourceID, let destinationID, let namespace else { throw .malformed }

        let payload: CastMessage.Payload = payloadType == 1 ? .binary(binary ?? Data()) : .string(text ?? "")
        return CastMessage(sourceID: sourceID, destinationID: destinationID, namespace: namespace, payload: payload)
    }
}

/// Collects bytes as they arrive and hands back whole messages. Frames can arrive split across reads, or several in
/// one read.
struct CastFrameDecoder {

    private var buffer: [UInt8] = []

    mutating func append(_ data: Data) throws(CastFrameError) -> [CastMessage] {
        buffer.append(contentsOf: data)
        var messages: [CastMessage] = []

        while buffer.count >= 4 {
            let length = Int(buffer[0]) << 24 | Int(buffer[1]) << 16 | Int(buffer[2]) << 8 | Int(buffer[3])
            guard length <= CastFrame.maximumLength else { throw .tooLarge(length) }
            guard buffer.count >= 4 + length else { break }

            let body = Data(buffer[4 ..< 4 + length])
            buffer.removeFirst(4 + length)
            try messages.append(CastFrame.decodeBody(body))
        }

        return messages
    }
}

private struct ProtoReader {

    let bytes: [UInt8]
    var index = 0

    var isAtEnd: Bool {
        index >= bytes.count
    }

    mutating func varint() throws(CastFrameError) -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0

        while shift < 64 {
            guard index < bytes.count else { throw .malformed }

            let byte = bytes[index]
            index += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 {
                return result
            }
            shift += 7
        }

        throw .malformed
    }

    mutating func lengthDelimited() throws(CastFrameError) -> ArraySlice<UInt8> {
        let length = try varint()
        guard length <= UInt64(bytes.count - index) else { throw .malformed }

        let end = index + Int(length)
        defer { index = end }
        return bytes[index ..< end]
    }

    mutating func string() throws(CastFrameError) -> String {
        guard let text = try String(bytes: lengthDelimited(), encoding: .utf8) else { throw .malformed }

        return text
    }

    mutating func skip(wireType: UInt64) throws(CastFrameError) {
        switch wireType {
        case 0:
            _ = try varint()
        case 1:
            try advance(8)
        case 2:
            _ = try lengthDelimited()
        case 5:
            try advance(4)
        default:
            throw .malformed
        }
    }

    private mutating func advance(_ count: Int) throws(CastFrameError) {
        guard bytes.count - index >= count else { throw .malformed }

        index += count
    }
}

private extension Data {

    mutating func appendVarint(_ value: UInt64) {
        var value = value
        while value >= 0x80 {
            append(UInt8(value & 0x7F) | 0x80)
            value >>= 7
        }
        append(UInt8(value))
    }

    mutating func appendVarintField(_ field: UInt64, _ value: UInt64) {
        appendVarint(field << 3)
        appendVarint(value)
    }

    mutating func appendBytesField(_ field: UInt64, _ data: Data) {
        appendVarint(field << 3 | 2)
        appendVarint(UInt64(data.count))
        append(data)
    }
}
