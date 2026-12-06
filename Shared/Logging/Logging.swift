//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Logging
import StarkfinKit

extension Logger {

    static func swiftfin() -> Logger {
        Logger(label: "org.jellyfin.swiftfin")
    }
}

struct SwiftfinConsoleHandler: LogHandler {

    var logLevel: Logger.Level = .trace
    var metadata: Logger.Metadata = [:]

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get {
            metadata[key]
        }
        set(newValue) {
            metadata[key] = newValue
        }
    }

    func log(
        event: LogEvent
    ) {
        let line = "[\(event.level.emoji) \(event.level.rawValue.capitalized)] \(event.file.shortFileName)#\(event.line):\(event.function) \(event.message)"
        let meta = (event.metadata ?? [:]).merging(self.metadata) { _, new in new }
        let metadataString = meta.map { "\t- \($0): \($1)" }.joined(separator: "\n")

        print(line)

        if metadataString.isNotEmpty {
            print(metadataString)
        }
    }
}

// Starkfin: every message and its metadata go through `LogRedaction` before any handler, so no sign-in token,
// password or PIN reaches Settings > Logs, which every profile can read (NER-951). Upstream logs the socket URL,
// which carries the token as `ApiKey`.
struct StarkfinRedactingLogHandler: LogHandler {

    private var wrapped: any LogHandler

    init(wrapping wrapped: any LogHandler) {
        self.wrapped = wrapped
    }

    var logLevel: Logger.Level {
        get { wrapped.logLevel }
        set { wrapped.logLevel = newValue }
    }

    var metadata: Logger.Metadata {
        get { wrapped.metadata }
        set { wrapped.metadata = newValue.mapValues(Self.redacted) }
    }

    var metadataProvider: Logger.MetadataProvider? {
        get { wrapped.metadataProvider }
        set { wrapped.metadataProvider = newValue }
    }

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { wrapped[metadataKey: key] }
        set { wrapped[metadataKey: key] = newValue.map(Self.redacted) }
    }

    func log(event: LogEvent) {
        var event = event
        event.message = Logger.Message(stringLiteral: LogRedaction.redact(event.message.description))
        event.metadata = event.metadata?.mapValues(Self.redacted)
        wrapped.log(event: event)
    }

    private static func redacted(_ value: Logger.Metadata.Value) -> Logger.Metadata.Value {
        switch value {
        case let .string(string):
            .string(LogRedaction.redact(string))
        case let .stringConvertible(convertible):
            .string(LogRedaction.redact(convertible.description))
        case let .dictionary(dictionary):
            .dictionary(dictionary.mapValues(redacted))
        case let .array(array):
            .array(array.map(redacted))
        }
    }
}

extension Logger.Level {
    var emoji: String {
        switch self {
        case .trace:
            "🟣"
        case .debug:
            "🔵"
        case .info:
            "🟢"
        case .notice:
            "🟠"
        case .warning:
            "🟡"
        case .error:
            "🔴"
        case .critical:
            "💥"
        }
    }
}
