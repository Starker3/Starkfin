//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What the sign-in screen says when signing in fails (NER-803), instead of
/// "Response status code was unacceptable: 401."
public enum SignInErrorMessage {

    /// The server answered 401 to `POST /Users/AuthenticateByName`.
    public static let wrongCredentials = "Wrong username or password. Try again."

    /// The request never reached the server.
    public static let unreachable = "Can't reach the server. Check that it's on and the address is right, then try again."

    /// The server didn't answer in time.
    public static let timedOut = "The server took too long to answer. Try again."

    /// - Parameters:
    ///   - statusCode: The HTTP status the server answered with, if it answered.
    ///   - urlError: The network error, if the request got no answer.
    ///   - isPasswordSignIn: The error came from `POST /Users/AuthenticateByName`. Only there does a 401
    ///     mean a wrong username or password; elsewhere (an expired Quick Connect code, a proxy in front
    ///     of the server) it keeps its own message.
    /// - Returns: The plain message, or `nil` to keep the error's own message.
    public static func message(statusCode: Int?, urlError: URLError.Code?, isPasswordSignIn: Bool = false) -> String? {
        if statusCode == 401, isPasswordSignIn {
            return wrongCredentials
        }

        guard let urlError else { return nil }

        switch urlError {
        case .timedOut:
            return timedOut
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost, .notConnectedToInternet:
            return unreachable
        default:
            return nil
        }
    }
}
