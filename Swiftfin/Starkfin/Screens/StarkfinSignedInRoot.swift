//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Shell/StarkfinRootView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import SwiftUI

/// The signed-in root on iOS. Like the Apple TV's (`Swiftfin tvOS/Starkfin/Shell/StarkfinRootView.swift`), a newly
/// added profile first chooses its type (`StarkfinNewProfileView`), and the notice that no profile is Full shows
/// once. Then Starkfin's tabs (`StarkfinTabView`, part 2).
struct StarkfinSignedInRoot: View {

    @Injected(\.currentUserSession)
    private var userSession

    @Environment(\.scenePhase)
    private var scenePhase

    @State
    private var isResolved = false
    /// Set when the Seerr check says requests are on for this user; Requests then joins the tabs (part 3 spec §1).
    @State
    private var seerr: SeerrConnection?
    /// True until a check answers, on or off. An unanswered check (a timeout, no network, a server error, or cancelled
    /// by leaving `.active`) is asked again on the next activation, as on the Apple TV.
    @State
    private var isSeerrCheckPending = true
    @State
    private var isCheckingSeerr = false
    @State
    private var isShowingNoFullNotice = false
    @State
    private var newProfileStep: NewProfileStep?
    /// The libraries, for the iPad sidebar (`StarkfinTabView`). Empty until a load succeeds, and on iPhone.
    @State
    private var libraries: [StarkfinLibrary] = []
    /// A library load has worked, so activations stop asking (NER-1009).
    @State
    private var hasLoadedLibraries = false

    var body: some View {
        ZStack {
            if let newProfileStep, let userSession {
                StarkfinNewProfileView(user: userSession.user, server: userSession.server, step: newProfileStep) { _ in
                    self.newProfileStep = nil
                }
                .preferredColorScheme(.dark)
            } else if isShowingNoFullNotice, let userSession {
                StarkfinNoFullProfileView(user: userSession.user, server: userSession.server) {
                    userSession.user.starkfinHasSeenNoFullNotice = true
                    isShowingNoFullNotice = false
                }
                .preferredColorScheme(.dark)
            } else if isResolved {
                StarkfinTabView(libraries: libraries, seerr: seerr)
            } else {
                ProgressView()
            }
        }
        .onFirstAppear {
            resolveProfileType()
        }
        // A failed card or hero action says so, as on the Apple TV (NER-1005). The toast also shows over Settings
        // (`StarkfinPageToasts`, NER-952).
        .starkfinItemActionNotices(userSession)
        // Only the iPad's sidebar lists the libraries; the iPhone's Libraries tab loads its own list. Keyed on the
        // phase, as the Apple TV's `StarkfinRootView` is: leaving `.active` cancels a pending retry, and each return
        // to the foreground tries again until a load has worked (NER-1009).
        .task(id: scenePhase) {
            guard UIDevice.isPad, scenePhase == .active else { return }

            await loadLibraries()
        }
        // Seerr's check, beside the library load: it never holds up the tabs, and is capped at
        // `SeerrClient.statusTimeout` (part 3 spec §1). Keyed on the phase, so leaving `.active` cancels it, and an
        // unanswered check is asked again on the next activation (the Apple TV's `recheckSeerrIfPending`).
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }

            await checkSeerrIfPending()
        }
        // Homestead no longer listing a household profile turns Open straight into off (NER-956).
        .onNotification(.starkfinHouseholdDidChange) { _ in
            StarkfinOpenStraightInto.revalidate()
        }
        #if DEBUG
        // QA only: `-StarkfinQAExpireSession YES` acts out an expired sign-in once per launch (NER-935).
        .task {
            await StarkfinSessionExpiryNotice.expireForQAIfAsked()
        }
        #endif
    }

    /// Migrates profiles from before profile types, then asks a new profile to choose its type, or shows the
    /// no-Full notice once.
    private func resolveProfileType() {
        StarkfinProfileStore.migrate()
        // Accounts from before the household PIN switch keep what they ask for today, quietly (owner, 15 Nov).
        StarkfinHouseholdOpenPin.migrateAll()

        defer { isResolved = true }

        guard let user = userSession?.user else { return }

        if user.starkfinIsNewProfile {
            // Household profiles are never approvers (household ruling P6). A household main approves with its
            // household PIN, even before this device has a copy (NER-1006).
            newProfileStep = ProfileTypeRules.newProfileStep(
                for: user.id,
                in: StarkfinProfileStore.typeRuleSummaries,
                ownPinIDs: StarkfinProfileStore.ownPinIDs
            )
        } else {
            isShowingNoFullNotice = ProfileTypeRules.showsNoFullProfileNotice(
                in: StarkfinProfileStore.typeRuleSummaries,
                hasSeenNotice: user.starkfinHasSeenNoFullNotice
            )
        }
    }

    /// Asks whether requests are on, unless a check already answered. Errors are never shown (spec §1): a real no
    /// (inactive, unlinked, no plugin) hides Requests for the session; no answer stays pending.
    private func checkSeerrIfPending() async {
        guard isSeerrCheckPending, seerr == nil, !isCheckingSeerr else { return }

        isCheckingSeerr = true
        defer { isCheckingSeerr = false }

        let check = await SeerrConnection.check(userSession: userSession)
        if case .pending = check {
            return
        }

        isSeerrCheckPending = false
        seerr = check.connection
    }

    /// Loads the iPad sidebar's libraries behind the tabs, which never wait for them (plan Task 6 review). Like the
    /// Apple TV's `StarkfinRootView.loadWithRetry`: at once, then after about 2 and 5 seconds until one load
    /// succeeds, and again on every activation until one has (NER-1009). A failed load leaves the sidebar without
    /// library entries until a later one adds them (`StarkfinTabView` adds them in place); the Libraries tab loads its
    /// own list and falls back to Swiftfin's Media page.
    private func loadLibraries() async {
        guard !hasLoadedLibraries else { return }

        for delay in [Duration.zero, .seconds(2), .seconds(5)] {
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }

            if let result = await StarkfinLibrary.load(for: userSession) {
                libraries = result
                hasLoadedLibraries = true
                return
            }
        }
    }
}
