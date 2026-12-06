//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinSignInError.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Foundation
import Get

/// A failed sign-in in plain words (NER-803): a wrong username or password (HTTP 401 to the password
/// sign-in only), a server that can't be reached, or a timeout. Any other error keeps its own message.
enum StarkfinSignInError {

    /// `isPasswordSignIn`: the error came from `POST /Users/AuthenticateByName` (`UserSignInViewModel`'s
    /// sign-in), the only request whose 401 means a wrong username or password (NER-797).
    static func plain(_ error: Error, isPasswordSignIn: Bool) -> Error {
        var statusCode: Int?
        if case let APIError.unacceptableStatusCode(code) = error {
            statusCode = code
        }

        guard let message = SignInErrorMessage.message(
            statusCode: statusCode,
            urlError: (error as? URLError)?.code,
            isPasswordSignIn: isPasswordSignIn
        ) else {
            return error
        }

        return ErrorMessage(message)
    }

    /// Any request's error: a 401 keeps its own message.
    static func plain(_ error: Error) -> Error {
        plain(error, isPasswordSignIn: false)
    }
}
