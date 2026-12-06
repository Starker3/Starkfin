//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// One trailer as the picker sees it.
public struct TrailerInfo: Equatable, Sendable {

    public enum Source: Equatable, Sendable {
        /// A trailer on the server, with its length.
        case server(seconds: Double?)
        /// An online trailer (YouTube and the like), by its address.
        case online(url: String?)
    }

    public var name: String?
    public var source: Source

    public init(name: String?, source: Source) {
        self.name = name
        self.source = source
    }
}

/// The trailer picker's labels (NER-905): the menu read "Trailer, Trailer, Trailer" when the server named every
/// trailer "Trailer" or nothing.
public enum TrailerLabels {

    /// A trailer's own name when it's unique in the list and not just "Trailer"; otherwise "Trailer N", numbered
    /// across those, plus its length (server) or its site (online) when known.
    public static func titles(for trailers: [TrailerInfo], word: String = "Trailer") -> [String] {
        let names = trailers.map { trimmed($0.name) }
        let generic = Set(["trailer", word.lowercased()])

        var counts: [String: Int] = [:]
        for case let name? in names {
            counts[name.lowercased(), default: 0] += 1
        }

        var number = 0
        return zip(trailers, names).map { trailer, name in
            if let name, !generic.contains(name.lowercased()), counts[name.lowercased()] == 1 {
                return name
            }

            number += 1
            let label = "\(word) \(number)"
            return detail(trailer.source).map { "\(label) · \($0)" } ?? label
        }
    }

    private static func detail(_ source: TrailerInfo.Source) -> String? {
        switch source {
        case let .server(seconds):
            seconds.flatMap { $0 > 0 ? PlaybackTimeFormatter.clock($0) : nil }
        case let .online(url):
            url.flatMap(site)
        }
    }

    private static func site(_ url: String) -> String? {
        guard var host = URLComponents(string: url)?.host?.lowercased(), !host.isEmpty else { return nil }

        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }

        switch host {
        case "youtube.com", "m.youtube.com", "youtu.be", "youtube-nocookie.com":
            return "YouTube"
        case "vimeo.com", "player.vimeo.com":
            return "Vimeo"
        case "trailers.apple.com", "tv.apple.com":
            return "Apple TV"
        default:
            return host
        }
    }

    private static func trimmed(_ name: String?) -> String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }

        return name
    }
}
