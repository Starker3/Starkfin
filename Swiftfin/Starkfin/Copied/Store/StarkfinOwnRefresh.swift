//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Store/StarkfinOwnRefresh.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

/// Marks the work a `ContentGroupViewModel` refresh does, so the view model can tell store changes
/// raised by its own fetches from changes made elsewhere.
///
/// `ItemStore` reports a change synchronously while a fetch's result is stored, inside the task that
/// stored it. A rebuilding refresh, everything it awaits and the child refreshes it starts (Swift tasks
/// inherit task-local values) run with `owner` set to the view model, so its change observer can skip
/// its own fetches. A socket `UserDataChanged`, the player or a button press runs outside that task and
/// still requests a rebuild, and so does a refresh that only reloads the groups' view models.
enum StarkfinOwnRefresh {

    @TaskLocal
    static var owner: ObjectIdentifier? = nil

    static func isRunning(for object: AnyObject?) -> Bool {
        guard let object else { return false }

        return owner == ObjectIdentifier(object)
    }
}
