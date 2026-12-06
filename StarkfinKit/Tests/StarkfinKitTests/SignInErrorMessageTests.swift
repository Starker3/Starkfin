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

struct SignInErrorMessageTests {

    @Test
    func `a 401 from the password sign-in is a wrong username or password`() {
        #expect(
            SignInErrorMessage.message(statusCode: 401, urlError: nil, isPasswordSignIn: true)
                == "Wrong username or password. Try again."
        )
    }

    @Test
    func `a 401 from any other request keeps its own message`() {
        // An expired Quick Connect code, or a proxy in front of the server.
        #expect(SignInErrorMessage.message(statusCode: 401, urlError: nil) == nil)
        #expect(SignInErrorMessage.message(statusCode: 401, urlError: nil, isPasswordSignIn: false) == nil)
    }

    @Test
    func `the password sign-in's network errors read the same`() {
        #expect(SignInErrorMessage.message(statusCode: nil, urlError: .timedOut, isPasswordSignIn: true) == SignInErrorMessage.timedOut)
        #expect(SignInErrorMessage.message(statusCode: 500, urlError: nil, isPasswordSignIn: true) == nil)
    }

    @Test
    func `a server that can't be reached says so`() {
        let codes: [URLError.Code] = [
            .cannotFindHost,
            .cannotConnectToHost,
            .dnsLookupFailed,
            .networkConnectionLost,
            .notConnectedToInternet,
        ]

        for code in codes {
            #expect(SignInErrorMessage.message(statusCode: nil, urlError: code) == SignInErrorMessage.unreachable)
        }
    }

    @Test
    func `a timeout has its own wording`() {
        #expect(SignInErrorMessage.message(statusCode: nil, urlError: .timedOut) == "The server took too long to answer. Try again.")
    }

    @Test
    func `other errors keep their own message`() {
        #expect(SignInErrorMessage.message(statusCode: 500, urlError: nil) == nil)
        #expect(SignInErrorMessage.message(statusCode: 403, urlError: nil) == nil)
        #expect(SignInErrorMessage.message(statusCode: nil, urlError: .cancelled) == nil)
        #expect(SignInErrorMessage.message(statusCode: nil, urlError: .secureConnectionFailed) == nil)
        #expect(SignInErrorMessage.message(statusCode: nil, urlError: nil) == nil)
    }
}
