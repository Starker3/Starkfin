//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Pages through `GET request` for the Requests page. The Jellyfin Enhanced proxy forwards only `take`,
/// `skip` and `filter` (no `requestedBy`, and no per-user request list), and Seerr lists every user's
/// requests to an admin, newest first. One page of the newest 100 could miss all of one person's
/// requests once the household passed 100, so the scan reads older pages until it has found
/// `enough` of the user's own, the list ends, or `maxPages` pages were read (A10X: a few small fetches,
/// not the whole history).
public struct MyRequestsScan: Equatable, Sendable {

    /// Why the scan stopped.
    public enum Stop: Equatable, Sendable {
        /// The server has no older requests: everything was checked.
        case listEnded
        /// At least `enough` of the user's requests were found.
        case enoughFound
        /// `maxPages` pages were read first, so older requests weren't checked.
        case pageCap
    }

    public static let defaultPageSize = 100
    public static let defaultMaxPages = 5
    public static let defaultEnough = 50

    public let userID: Int
    public let pageSize: Int
    public let maxPages: Int
    public let enough: Int

    public private(set) var pagesRead = 0
    /// `nil` while more pages are wanted.
    public private(set) var stop: Stop?

    /// The user's requests found so far, in server order.
    private var found: [SeerrMediaRequest] = []
    private var foundIDs: Set<Int> = []

    public init(
        userID: Int,
        pageSize: Int = MyRequestsScan.defaultPageSize,
        maxPages: Int = MyRequestsScan.defaultMaxPages,
        enough: Int = MyRequestsScan.defaultEnough
    ) {
        self.userID = userID
        self.pageSize = max(1, pageSize)
        self.maxPages = max(1, maxPages)
        self.enough = max(1, enough)
    }

    /// The `skip` for the next page, or `nil` when the scan is done.
    public var nextSkip: Int? {
        stop == nil ? pagesRead * pageSize : nil
    }

    /// Adds the page fetched at `nextSkip`. A request seen on an earlier page (the list shifts when
    /// someone requests something between fetches) is kept once.
    public mutating func add(page results: [SeerrMediaRequest]) {
        guard stop == nil else { return }

        pagesRead += 1

        for request in results where request.requestedBy?.id == userID {
            if foundIDs.insert(request.id).inserted {
                found.append(request)
            }
        }

        if results.count < pageSize {
            stop = .listEnded
        } else if found.count >= enough {
            stop = .enoughFound
        } else if pagesRead >= maxPages {
            stop = .pageCap
        }
    }

    /// The user's requests found, newest first.
    public var requests: [SeerrMediaRequest] {
        MyRequests.filter(found, userID: userID)
    }

    /// `true` when the page cap stopped the scan before the list ended, so the user may have older
    /// requests that aren't listed.
    public var stoppedAtCap: Bool {
        stop == .pageCap
    }

    /// The Requests page text when no request of the user's was found.
    public var emptyMessage: String {
        MyRequests.emptyMessage(stoppedAtCap: stoppedAtCap, checkedCount: pagesRead * pageSize)
    }
}

public extension MyRequests {

    /// The Requests page text when the list is empty. `checkedCount` is how many of the newest
    /// requests were checked when the page cap stopped the scan.
    static func emptyMessage(stoppedAtCap: Bool, checkedCount: Int) -> String {
        guard stoppedAtCap else { return "Titles you request appear here." }

        return "None of the newest \(checkedCount) requests are yours. Older requests aren't listed here."
    }
}
