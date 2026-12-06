//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import Network

/// A Chromecast (or a TV with Chromecast built in) found on the local network.
public struct CastDevice: Identifiable, Hashable, Sendable {

    /// The TXT record's `id`: stable across restarts and network changes.
    public let id: String
    /// The name a person gave it ("Living Room TV"), from the TXT record's `fn`.
    public let name: String
    /// The TXT record's `md` ("Chromecast", "Google TV Streamer").
    public let model: String?
    /// The Bonjour service. Connections go to it directly, so no IP address is ever looked up.
    public let endpoint: NWEndpoint

    public init(id: String, name: String, model: String?, endpoint: NWEndpoint) {
        self.id = id
        self.name = name
        self.model = model
        self.endpoint = endpoint
    }

    /// `ca` bit 0: the device has a video output. Speakers and speaker groups don't, and the Default Media Receiver
    /// can't play video on them.
    static let videoOutputCapability = 1

    /// A device from its Bonjour TXT record, or `nil` when it has no `id` or says it can't show video.
    /// A missing or unreadable `ca` counts as able, so an unusual TV isn't hidden.
    static func make(txt: [String: String], serviceName: String, endpoint: NWEndpoint) -> CastDevice? {
        guard let id = txt["id"], !id.isEmpty else { return nil }

        if let capabilities = txt["ca"].flatMap(Int.init), capabilities & videoOutputCapability == 0 {
            return nil
        }

        let name = txt["fn"].flatMap { $0.isEmpty ? nil : $0 } ?? serviceName
        let model = txt["md"].flatMap { $0.isEmpty ? nil : $0 }
        return CastDevice(id: id, name: name, model: model, endpoint: endpoint)
    }

    /// One entry per device (a device can be seen on two interfaces), sorted by name.
    static func list(_ devices: [CastDevice]) -> [CastDevice] {
        var seen = Set<String>()
        let unique = devices.filter { seen.insert($0.id).inserted }
        return unique.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Finds Chromecasts with Bonjour (`_googlecast._tcp`). The app's Info.plist must list that service in
/// `NSBonjourServices`.
@MainActor
public final class CastBrowser {

    public static let serviceType = "_googlecast._tcp"

    public private(set) var devices: [CastDevice] = []
    public var onChange: (([CastDevice]) -> Void)?

    private var browser: NWBrowser?

    public init() {}

    public func start() {
        guard browser == nil else { return }

        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: NWParameters())
        self.browser = browser

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                self?.update(results)
            }
        }
        browser.start(queue: .main)
    }

    /// Stops looking. The last list stays, as Google's SDK kept it.
    public func stop() {
        browser?.cancel()
        browser = nil
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        let found = results.compactMap { result -> CastDevice? in
            guard case let .service(name, _, _, _) = result.endpoint,
                  case let .bonjour(record) = result.metadata else { return nil }

            return CastDevice.make(txt: record.dictionary, serviceName: name, endpoint: result.endpoint)
        }

        devices = CastDevice.list(found)
        onChange?(devices)
    }
}
