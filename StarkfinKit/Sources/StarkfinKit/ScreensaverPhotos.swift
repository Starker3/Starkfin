//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import CryptoKit
import Foundation

public struct ScreensaverPhotoSize: Codable, Equatable, Sendable {
    public let sha256: String
    public let bytes: Int
}

public struct ScreensaverPhoto: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let place: String
    public let credit: String
    public let licence: String
    public let licenceUrl: String
    public let sourceUrl: String
    public let clock: ScreensaverCorner?
    public let caption: ScreensaverCorner?
    /// Keyed "1080" and "2160".
    public let sizes: [String: ScreensaverPhotoSize]
}

public struct ScreensaverPhotoList: Codable, Equatable, Sendable {
    public let version: Int
    public let photos: [ScreensaverPhoto]
}

public enum ScreensaverPhotos {

    public static let publicKeyBase64 = "/yNorqgI4dfJW4X2aN4di/E/acF8TprIQZxhiSrMSwc="
    public static let firstSync: TimeInterval = 120
    public static let syncEvery: TimeInterval = 86400

    private static let size2160 = "2160"

    /// Verifies the Ed25519 signature over `data` exactly, then decodes and validates. nil on any failure.
    public static func parse(data: Data, signature: Data, publicKey: Curve25519.Signing.PublicKey) -> ScreensaverPhotoList? {
        guard publicKey.isValidSignature(signature, for: data),
              let list = try? JSONDecoder().decode(ScreensaverPhotoList.self, from: data),
              isValid(list) else { return nil }

        return list
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Objects to fetch (missing 2160 shas, in list order) and to delete (stored shas not in the list).
    public static func syncPlan(list: ScreensaverPhotoList, have: Set<String>) -> (fetch: [ScreensaverPhotoSize], remove: [String]) {
        var listed = Set<String>()
        for photo in list.photos {
            for size in photo.sizes.values {
                listed.insert(size.sha256)
            }
        }
        var seen = Set<String>()
        var fetch: [ScreensaverPhotoSize] = []
        for photo in list.photos {
            guard let big = photo.sizes[size2160], !have.contains(big.sha256), seen.insert(big.sha256).inserted else { continue }

            fetch.append(big)
        }
        return (fetch, have.subtracting(listed).sorted())
    }

    /// Photos with their 2160 file on disk, in list order.
    public static func showable(list: ScreensaverPhotoList, have: Set<String>) -> [ScreensaverPhoto] {
        list.photos.filter { photo in
            photo.sizes[size2160].map { have.contains($0.sha256) } ?? false
        }
    }

    /// 60·2^(n-1) seconds, capped at 3600; 0 for n <= 0.
    public static func backoff(failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        guard failures < 8 else { return 3600 }

        return min(3600, 60 * TimeInterval(1 << (failures - 1)))
    }

    // MARK: - Validation

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    private static func isValid(_ list: ScreensaverPhotoList) -> Bool {
        guard list.version == 1 else { return false }

        var ids = Set<String>()
        for photo in list.photos {
            guard matches(photo.id, "^[a-z0-9-]{1,64}$"), ids.insert(photo.id).inserted, photo.sizes["1080"] != nil else { return false }

            for size in photo.sizes.values {
                guard matches(size.sha256, "^[0-9a-f]{64}$"), size.bytes >= 1 else { return false }
            }
            if let clock = photo.clock, clock != .topLeft, clock != .topRight {
                return false
            }
            if let caption = photo.caption, caption != .bottomLeft, caption != .bottomRight {
                return false
            }
        }
        return true
    }
}
