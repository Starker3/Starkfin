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

struct ItemActionNoticeTests {

    private struct ServerAnswer: Error {}

    @Test
    func `no network says the server couldn't be reached`() {
        #expect(ItemActionNotice.message(for: URLError(.notConnectedToInternet), statusCode: nil) == ItemActionNotice.unreachable)
        #expect(ItemActionNotice.message(for: URLError(.timedOut), statusCode: nil) == ItemActionNotice.unreachable)
        #expect(ItemActionNotice.message(for: URLError(.cannotConnectToHost), statusCode: nil) == ItemActionNotice.unreachable)
    }

    @Test
    func `a cancelled call shows nothing`() {
        #expect(ItemActionNotice.message(for: CancellationError(), statusCode: nil) == nil)
        #expect(ItemActionNotice.message(for: URLError(.cancelled), statusCode: nil) == nil)
    }

    @Test
    func `a 401 shows nothing, as Who's Watching explains the expired sign-in`() {
        #expect(ItemActionNotice.message(for: ServerAnswer(), statusCode: 401) == nil)
    }

    @Test
    func `a 404 says the item isn't available any more`() {
        #expect(ItemActionNotice.message(for: ServerAnswer(), statusCode: 404) == "This isn't available any more.")
    }

    @Test
    func `any other failure says it didn't work, never the error's own text`() {
        #expect(ItemActionNotice.message(for: ServerAnswer(), statusCode: 500) == "That didn't work. Try again in a moment.")
        #expect(ItemActionNotice.message(for: ServerAnswer(), statusCode: 403) == ItemActionNotice.failed)
        #expect(ItemActionNotice.message(for: ServerAnswer(), statusCode: nil) == ItemActionNotice.failed)
    }
}
