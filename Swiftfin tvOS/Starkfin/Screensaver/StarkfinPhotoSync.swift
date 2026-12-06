//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import Logging
import StarkfinKit

/// Downloads the Landscapes photos in the background (NER-933), as Starkfin-other does on Samsung.
///
/// 2 minutes after Starkfin opens, then every 24 hours; failures back off 1, 2, 4 … 60 minutes. Never while a
/// video plays, one file at a time, and every file's fingerprint is checked against the signed list before it
/// is kept. Nothing is shown to the user.
@MainActor
final class StarkfinPhotoSync {

    private enum Outcome: String {
        case done
        case failed
        case playing
    }

    private struct BadResponse: Error {}

    static let shared = StarkfinPhotoSync()

    /// The only place photos are fetched from: the list, its signature and `objects/<sha256>`.
    static let baseURL = URL(string: "https://starker3.github.io/Starkfin-other/screensaver/")!

    /// Playing: nothing was fetched, so look again soon (as on Samsung).
    private static let retryWhilePlaying: TimeInterval = 10 * 60

    private static let logger = Logger.swiftfin()

    private var task: Task<Void, Never>?
    private var failures = 0

    /// No URL cache: the files go to the photo store, and 80 MB in the URL cache would only be a second copy.
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60
        return URLSession(configuration: configuration)
    }()

    private init() {}

    func start() {
        guard task == nil else { return }

        var first = ScreensaverPhotos.firstSync
        #if DEBUG
        // `-StarkfinScreensaverSyncNow`: the first run starts at once, for simulator checks.
        if ProcessInfo.processInfo.arguments.contains("-StarkfinScreensaverSyncNow") {
            first = 1
        }
        #endif

        task = Task { [weak self, first] in
            var delay = first
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
                guard let self else { return }

                let outcome = await self.run()
                delay = self.delay(after: outcome)
                Self.logger.info("[screensaver] photo sync \(outcome.rawValue), next in \(Int(delay / 60)) min")
            }
        }
    }

    private func delay(after outcome: Outcome) -> TimeInterval {
        switch outcome {
        case .done:
            failures = 0
            return ScreensaverPhotos.syncEvery

        case .failed:
            failures += 1
            return ScreensaverPhotos.backoff(failures: failures)

        case .playing:
            return Self.retryWhilePlaying
        }
    }

    private var isPlaying: Bool {
        StarkfinScreensaverController.shared.isPlaying
    }

    // MARK: - One run

    private func run() async -> Outcome {
        guard !isPlaying else { return .playing }

        let store = StarkfinPhotoStore.shared
        var listIsFresh = false
        var list: ScreensaverPhotoList?

        do {
            let data = try await fetch("photos.json")
            let signature = try await fetch("photos.sig")
            list = StarkfinPhotoStore.verify(data: data, signature: signature)
            if list != nil {
                listIsFresh = true
                do {
                    try await store.saveList(data: data, signature: signature)
                } catch {
                    Self.logger.warning("[screensaver] could not save the photo list: \(error.localizedDescription)")
                }
            } else {
                Self.logger.warning("[screensaver] photo list did not verify, using the cached one")
            }
        } catch {
            Self.logger.warning("[screensaver] photo list fetch failed, using the cached one: \(error.localizedDescription)")
        }

        // The server's list is out of reach or bad: the cached set is still kept in step, but the run counts as a
        // failure so the next try backs off instead of waiting a day.
        if list == nil {
            list = await store.cachedList()
        }
        guard let list else { return .failed }

        let plan = await ScreensaverPhotos.syncPlan(list: list, have: store.have())

        // Removals first: on a nearly full Apple TV the space they free is there before any download needs it.
        for sha in plan.remove {
            do {
                try await store.remove(sha)
            } catch {
                Self.logger.warning("[screensaver] could not delete photo \(sha.prefix(8)): \(error.localizedDescription)")
            }
        }

        var saved = 0
        defer {
            Self.logger.info("[screensaver] photos: \(saved) downloaded, \(plan.remove.count) removed, \(list.photos.count) listed")
        }

        for file in plan.fetch {
            guard !isPlaying else {
                await store.tidy()
                return .playing
            }
            guard StarkfinPhotoStore.isFingerprint(file.sha256) else { continue }

            let data: Data
            do {
                data = try await fetch("objects/\(file.sha256)")
            } catch {
                Self.logger.warning("[screensaver] photo download failed (\(file.sha256.prefix(8))): \(error.localizedDescription)")
                await store.tidy()
                return .failed
            }

            do {
                switch try await store.save(data, sha: file.sha256) {
                case .saved:
                    saved += 1
                case .mismatch:
                    Self.logger.warning("[screensaver] photo fingerprint mismatch, skipped \(file.sha256.prefix(8))")
                case .noSpace:
                    // No smaller set to fall back to on the Apple TV: keep what's there and try again tomorrow.
                    Self.logger.warning("[screensaver] no space for photos, stopping this run")
                    return .done
                }
            } catch {
                Self.logger.warning("[screensaver] could not save photo \(file.sha256.prefix(8)): \(error.localizedDescription)")
                await store.tidy()
                return .failed
            }
        }

        await store.tidy()
        return listIsFresh ? .done : .failed
    }

    /// GETs a file under the base URL. `path` is a fixed name or `objects/` plus a checked fingerprint.
    private func fetch(_ path: String) async throws -> Data {
        let url = Self.baseURL.appendingPathComponent(path, isDirectory: false)
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw BadResponse() }

        return data
    }
}
