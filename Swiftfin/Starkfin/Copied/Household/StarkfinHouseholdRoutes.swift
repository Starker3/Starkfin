//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdRoutes.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import SwiftUI

extension NavigationRoute {

    /// A household main account signs in again (spec 4): upstream's sign-in sheet with its username filled
    /// in. The new sign-in replaces the stored one without asking.
    static func starkfinSignInAgain(server: ServerState, username: String) -> NavigationRoute {
        NavigationRoute(
            id: "userSignIn",
            style: .sheet
        ) {
            // iOS: the Starkfin sign-in, with its own PIN prompt (plan Task 6).
            StarkfinPinHost {
                StarkfinUserSignInView(server: server, username: username)
            }
        }
    }
}

extension NavigationRoute {

    /// A new household profile (spec 4a, 6). From Settings it's pushed. From Who's Watching it's a sheet,
    /// with its own PIN prompts, and the new profile opens once it's created.
    static func starkfinHouseholdNewProfile(mainID: String, masterPin: HouseholdMasterPin, opensAfterCreate: Bool) -> NavigationRoute {
        NavigationRoute(
            id: "starkfinHouseholdNewProfile",
            style: opensAfterCreate ? .sheet : .push(.automatic)
        ) {
            // iOS: its own PIN prompt both ways: a pushed page doesn't get the Settings sheet's (plan ruling R11).
            StarkfinPinHost {
                // Shows the app's toasts itself, as the household profile's page does (NER-952): the household
                // refresh after creating can post "PIN to leave is now off …". Both ways: a sheet covers the app
                // root's toasts too.
                StarkfinPageToasts {
                    StarkfinHouseholdProfileForm(mainID: mainID, masterPin: masterPin, opensAfterCreate: opensAfterCreate)
                }
            }
        }
    }
}

extension NavigationRoute {

    /// A household profile's page in Settings > Profiles > Household profiles (spec 6). It shows the app's
    /// toasts itself, so "PIN to leave is now off for …" (spec 5) is seen while it's open (final QA B2).
    static func starkfinManageHouseholdProfile(mainID: String, profileID: String, onChange: @escaping () -> Void) -> NavigationRoute {
        NavigationRoute(id: "starkfinManageHouseholdProfile") {
            // iOS: its own PIN prompt: a pushed page doesn't get the Settings sheet's (plan ruling R11).
            StarkfinPinHost {
                StarkfinPageToasts {
                    StarkfinManageHouseholdProfileView(mainID: mainID, profileID: profileID, onChange: onChange)
                }
            }
        }
    }
}

/// The app's toasts on a page that Settings presents full screen. The app's own toast overlay sits under
/// that presentation, so a toast posted while the page is open was never seen. This overlay shows the same
/// `ToastProxy`: a toast presented anywhere in the app shows here too.
struct StarkfinPageToasts<Content: View>: View {

    @Toaster
    private var toaster

    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        OverlayToastView(proxy: toaster) {
            content
        }
    }
}
