//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What a detail page does when the app comes back to the foreground (NER-1039).
public enum DetailComebackRefresh: Equatable, Sendable {

    /// Nothing: a quick trip away, or the page has nothing loaded to bring up to date.
    case none
    /// Rebuild the page now: it's on screen.
    case rebuildNow
    /// Rebuild the page when it's next shown: another page or tab is in front of it.
    case rebuildOnAppear
}

/// A detail page learns of watching elsewhere from the server's socket. Messages sent while the app was in the
/// background are lost, so a page left open while a TV played several episodes kept its old play target: Play and
/// "Play on…" started the first episode again (NER-1039). Coming back, the page rebuilds, which asks the server for
/// the next-up episode and the resume point again.
public enum DetailComebackRules {

    /// Shorter trips to another app leave this one running with its socket connected, so the page heard any change.
    public static let minimumAwaySeconds: TimeInterval = 5

    /// - Parameters:
    ///   - awaySeconds: How long the app was in the background while this page existed; `nil` if it wasn't. Negative
    ///     (the clock moved back) counts as unknown, so as long.
    ///   - hasContent: The page has loaded. A page still loading gets fresh answers anyway; one showing an error has
    ///     its own Try again.
    ///   - isShown: The page is on screen, not under another page or behind another tab.
    public static func refresh(awaySeconds: TimeInterval?, hasContent: Bool, isShown: Bool) -> DetailComebackRefresh {
        guard let awaySeconds, hasContent, awaySeconds < 0 || awaySeconds >= minimumAwaySeconds else { return .none }

        return isShown ? .rebuildNow : .rebuildOnAppear
    }
}
