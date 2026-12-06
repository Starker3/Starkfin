//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

/// Review 2: the Requests page pages past the household's newest 100 requests.
struct MyRequestsScanTests {

    private let me = 1
    private let someoneElse = 4

    /// A request by `user`; a higher id is newer, as Seerr numbers them. Undated, so the list keeps the
    /// server's order (newest first); the date sort is covered by `SeerrRulesTests`.
    private func request(_ id: Int, by user: Int) -> SeerrMediaRequest {
        SeerrMediaRequest(id: id, status: 1, requestedBy: SeerrUserReference(id: user))
    }

    /// Requests `ids` by `user`, newest first, as a page arrives.
    private func page(_ ids: ClosedRange<Int>, by user: Int) -> [SeerrMediaRequest] {
        ids.reversed().map { request($0, by: user) }
    }

    @Test
    func `the defaults read up to five pages of 100 and stop at 50 of the users own`() {
        let scan = MyRequestsScan(userID: me)

        #expect(scan.pageSize == 100)
        #expect(scan.maxPages == 5)
        #expect(scan.enough == 50)
        #expect(scan.nextSkip == 0)
    }

    @Test
    func `a short first page ends the scan`() {
        var scan = MyRequestsScan(userID: me, pageSize: 10)

        scan.add(page: page(1 ... 3, by: me) + page(4 ... 5, by: someoneElse))

        #expect(scan.stop == .listEnded)
        #expect(scan.nextSkip == nil)
        #expect(scan.requests.map(\.id) == [3, 2, 1])
        #expect(!scan.stoppedAtCap)
    }

    @Test
    func `pages on with skip past a full page of other peoples requests`() {
        var scan = MyRequestsScan(userID: me, pageSize: 10)

        scan.add(page: page(11 ... 20, by: someoneElse))
        #expect(scan.stop == nil)
        #expect(scan.nextSkip == 10)

        scan.add(page: page(1 ... 3, by: me))
        #expect(scan.stop == .listEnded)
        #expect(scan.requests.map(\.id) == [3, 2, 1])
        #expect(scan.pagesRead == 2)
    }

    @Test
    func `stops once enough of the users requests are found`() {
        var scan = MyRequestsScan(userID: me, pageSize: 10, maxPages: 5, enough: 12)

        scan.add(page: page(31 ... 40, by: me))
        #expect(scan.stop == nil)

        scan.add(page: page(21 ... 30, by: me))
        #expect(scan.stop == .enoughFound)
        #expect(scan.nextSkip == nil)
        // Everything read is kept, not just `enough`.
        #expect(scan.requests.count == 20)
        #expect(scan.requests.first?.id == 40)
        #expect(!scan.stoppedAtCap)
    }

    @Test
    func `stops at the page cap and says older requests were not checked`() {
        var scan = MyRequestsScan(userID: me, pageSize: 10, maxPages: 3)

        scan.add(page: page(41 ... 50, by: someoneElse))
        scan.add(page: page(31 ... 40, by: someoneElse))
        #expect(scan.nextSkip == 20)
        scan.add(page: page(21 ... 30, by: someoneElse))

        #expect(scan.stop == .pageCap)
        #expect(scan.stoppedAtCap)
        #expect(scan.nextSkip == nil)
        #expect(scan.requests.isEmpty)
        #expect(scan.emptyMessage == "None of the newest 30 requests are yours. Older requests aren't listed here.")
    }

    @Test
    func `a full last page at the cap with some of the users requests is still marked as cut short`() {
        var scan = MyRequestsScan(userID: me, pageSize: 10, maxPages: 2)

        scan.add(page: page(11 ... 20, by: someoneElse))
        scan.add(page: page(9 ... 10, by: me) + page(1 ... 8, by: someoneElse))

        #expect(scan.stop == .pageCap)
        #expect(scan.requests.map(\.id) == [10, 9])
    }

    @Test
    func `an empty list ends at once with the usual empty text`() {
        var scan = MyRequestsScan(userID: me)

        scan.add(page: [])

        #expect(scan.stop == .listEnded)
        #expect(scan.requests.isEmpty)
        #expect(scan.emptyMessage == "Titles you request appear here.")
    }

    @Test
    func `a request that shifted onto the next page is listed once`() {
        var scan = MyRequestsScan(userID: me, pageSize: 3)

        // Someone requested something between the two fetches, so request 2 shows up on both pages.
        scan.add(page: [request(4, by: someoneElse), request(3, by: someoneElse), request(2, by: me)])
        scan.add(page: [request(2, by: me), request(1, by: me)])

        #expect(scan.stop == .listEnded)
        #expect(scan.requests.map(\.id) == [2, 1])
    }

    @Test
    func `pages added after the scan stopped are ignored`() {
        var scan = MyRequestsScan(userID: me, pageSize: 10)

        scan.add(page: page(1 ... 2, by: me))
        scan.add(page: page(3 ... 4, by: me))

        #expect(scan.pagesRead == 1)
        #expect(scan.requests.map(\.id) == [2, 1])
    }

    @Test
    func `the fixture page keeps the users requests newest first`() throws {
        let fixture = try SeerrJSON.decode(SeerrRequestPage.self, from: SeerrFixtures.requests)
        var scan = MyRequestsScan(userID: me)

        scan.add(page: fixture.results)

        #expect(scan.stop == .listEnded)
        #expect(scan.requests.map(\.id) == [53, 50])
    }

    @Test
    func `empty text without the cap is the usual one`() {
        #expect(MyRequests.emptyMessage(stoppedAtCap: false, checkedCount: 500) == "Titles you request appear here.")
        #expect(
            MyRequests.emptyMessage(stoppedAtCap: true, checkedCount: 500)
                == "None of the newest 500 requests are yours. Older requests aren't listed here."
        )
    }
}
