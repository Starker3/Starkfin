//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinSessionExpiryDelegate.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Defaults
import FactoryKit
import Foundation
import Get
import Logging
import os
import StarkfinKit

/// Spec 6: an expired or revoked token (HTTP 401) returns to Who's Watching. From there,
/// "Add profile" signs in again and upstream offers to replace the stored token.
/// Validation is otherwise Get's default: any non-2xx status throws `unacceptableStatusCode`.
final class StarkfinSessionExpiryDelegate: APIClientDelegate, Sendable {

    private static let logger = Logger.swiftfin()

    /// The user this client belongs to. A late 401 from a previous profile's client is ignored.
    let userID: String

    /// One-shot: only the first 401 on this client schedules a sign-out.
    private let hasScheduledSignOut = OSAllocatedUnfairLock(initialState: false)

    /// Paths whose 401 does not mean the session expired (Seerr proxy, Quick Connect authorize, Homestead's
    /// household profiles: a plugin refusal never signs anyone out, household profiles spec 3).
    private static let excludedPathFragments = ["/JellyfinEnhanced/", "/QuickConnect/", HomesteadAPI.basePath]

    init(userID: String) {
        self.userID = userID
    }

    func client(_ client: APIClient, validateResponse response: HTTPURLResponse, data: Data, task: URLSessionTask) throws {
        guard (200 ..< 300).contains(response.statusCode) else {
            if response.statusCode == 401, shouldSignOut(for: task) {
                Task { @MainActor [userID] in
                    let userSessionManager = Container.shared.userSessionManager()
                    let signedInUserID: String? = switch Defaults[.lastSignedInUserID] {
                    case let .signedIn(id): id
                    case .signedOut: nil
                    }

                    // A previous profile's client, or one whose profile is being switched away from, is ignored
                    // and logged as such, not as an expired session (NER-978).
                    guard let user = userSessionManager.currentSession?.user, SessionExpiryRules.signsOut(
                        clientUserID: userID,
                        currentUserID: user.id,
                        signedInUserID: signedInUserID
                    ) else {
                        Self.logger.debug("HTTP 401 for a profile that isn't the current one, ignored")
                        return
                    }

                    Self.logger.warning("Session expired (HTTP 401), showing Who's Watching")
                    StarkfinSessionExpiryNotice.post(username: user.username)
                    await userSessionManager.signOut(reason: .sessionExpired)
                }
            }

            throw APIError.unacceptableStatusCode(response.statusCode)
        }
    }

    private func shouldSignOut(for task: URLSessionTask) -> Bool {
        let path = task.originalRequest?.url?.path ?? ""
        for fragment in Self.excludedPathFragments where path.range(of: fragment, options: .caseInsensitive) != nil {
            return false
        }

        return hasScheduledSignOut.withLock { scheduled in
            guard !scheduled else { return false }

            scheduled = true
            return true
        }
    }
}

/// Whose sign-in just expired, so Who's Watching can say so once (m3).
@MainActor
enum StarkfinSessionExpiryNotice {

    private static var username: String?

    static func post(username: String) {
        self.username = username
    }

    /// The pending username, cleared so it shows only once.
    static func consume() -> String? {
        defer { username = nil }
        return username
    }
}

#if DEBUG
extension StarkfinSessionExpiryNotice {

    private static var hasExpiredForQA = false

    /// QA only (NER-935): with the launch argument `-StarkfinQAExpireSession YES`, this signs out once per
    /// launch, 5 s after the first sign-in, as an HTTP 401 would. Who's Watching after an expired sign-in
    /// can then be seen without revoking a token.
    static func expireForQAIfAsked() async {
        guard !hasExpiredForQA, UserDefaults.standard.bool(forKey: "StarkfinQAExpireSession") else { return }

        hasExpiredForQA = true

        do {
            try await Task.sleep(for: .seconds(5))
        } catch {
            return
        }

        let userSessionManager = Container.shared.userSessionManager()
        guard let user = userSessionManager.currentSession?.user else { return }

        post(username: user.username)
        await userSessionManager.signOut(reason: .sessionExpired)
    }
}
#endif
