//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import Foundation

/// Whether the signed-in server answers right now (NER-887). Jellyfin's `/System/Ping` needs no sign-in and
/// does no work. Only a 2xx counts: a starting server answers 503.
enum StarkfinServerPing {

    static let timeout: TimeInterval = 4

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// `nil` when nobody is signed in.
    @MainActor
    static func isReachable() async -> Bool? {
        guard let url = Container.shared.currentUserSession()?.client.configuration.url else { return nil }

        do {
            let (_, response) = try await session.data(from: url.appending(path: "System/Ping"))
            return (response as? HTTPURLResponse).map { (200 ..< 300).contains($0.statusCode) } ?? false
        } catch {
            return false
        }
    }
}
