//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What both apps say when a card's Mark watched, Favourite, Media Info or Play fails (NER-1005). Plain words, never
/// the error's own text, which for a server answer reads "Response status code was unacceptable: 404."
public enum ItemActionNotice {

    public static let unreachable = "Couldn't reach the server. Try again in a moment."
    public static let unavailable = "This isn't available any more."
    public static let failed = "That didn't work. Try again in a moment."

    /// - Parameters:
    ///   - error: What the action threw.
    ///   - statusCode: The HTTP status Jellyfin answered with, if it answered.
    /// - Returns: The notice, or `nil` to show nothing: for a cancelled call, which nobody needs telling about, and
    ///   for a 401, which signs the profile out to Who's Watching with its own message (NER-945, NER-978).
    public static func message(for error: any Error, statusCode: Int?) -> String? {
        if error is CancellationError {
            return nil
        }

        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? nil : unreachable
        }

        switch statusCode {
        case 401:
            return nil
        case 404:
            return unavailable
        default:
            return failed
        }
    }
}
