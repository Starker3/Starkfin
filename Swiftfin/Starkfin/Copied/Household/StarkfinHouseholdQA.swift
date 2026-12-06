//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdQA.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

#if DEBUG
import Foundation

/// QA only (household plan D8), from launch arguments:
/// - `-StarkfinQAHomesteadMissing YES`: every Homestead call answers 404, as a server without the plugin does.
/// - `-StarkfinQAMainSignInRefused YES`: `/list` and `/switch` answer 401, as for a revoked main sign-in.
/// - `-StarkfinQAServer <name or URL>`: Who's Watching shows that stored server, or connects to the URL.
/// - `-StarkfinQAAskOpenQuestion YES`: at launch, every account's household PIN question counts as not asked
///   yet, so the next change to profiles asks it again (owner, 15 Nov). The switch itself is kept.
/// - `-StarkfinQAFullWithoutApproval YES`: a newly signed-in account chooses Full without another Full profile's
///   PIN, for a test account on a TV whose other Full profiles' PINs aren't known.
enum StarkfinHouseholdQA {

    static var fullWithoutApproval: Bool {
        UserDefaults.standard.bool(forKey: "StarkfinQAFullWithoutApproval")
    }

    static var asksOpenQuestionAgain: Bool {
        UserDefaults.standard.bool(forKey: "StarkfinQAAskOpenQuestion")
    }

    static var homesteadMissing: Bool {
        UserDefaults.standard.bool(forKey: "StarkfinQAHomesteadMissing")
    }

    static var mainSignInRefused: Bool {
        UserDefaults.standard.bool(forKey: "StarkfinQAMainSignInRefused")
    }

    static var server: String? {
        UserDefaults.standard.string(forKey: "StarkfinQAServer")
    }

    /// Throws the refusal a hook asks for, before the request is sent.
    static func refusal(for path: String) throws {
        if homesteadMissing {
            throw HomesteadHTTPError(status: 404, refusal: nil, message: nil)
        }
        if mainSignInRefused, path == "list" || path == "switch" {
            throw HomesteadHTTPError(status: 401, refusal: nil, message: nil)
        }
    }
}
#endif
