//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import SwiftUI

/// Signed-in root on tvOS: loads libraries once, then shows the sidebar shell. A newly added profile
/// first chooses its type (`StarkfinNewProfileView`).
struct StarkfinRootView: View {

    /// Extra attempts per activation while a failed load has left the library list empty.
    private static let retryDelays: [Duration] = [.seconds(2), .seconds(5)]

    @Injected(\.currentUserSession)
    private var userSession

    @Environment(\.scenePhase)
    private var scenePhase

    @State
    private var libraries: [StarkfinLibrary]?
    /// True once a load succeeded, even with no libraries: a profile that sees none isn't reloaded
    /// (with a Seerr check each time) on every activation (NER-868 L8).
    @State
    private var hasLoadedLibraries = false
    /// Set when the Seerr check answers, which can be after `libraries` are shown; it adds Requests
    /// to the sidebar in place.
    @State
    private var seerr: SeerrConnection?
    /// Set when the Seerr check went unanswered (cancelled when the scene left `.active`, a timeout,
    /// no network, a server error) after the libraries were committed. The next activation runs the
    /// check once more.
    @State
    private var isSeerrCheckPending = false
    @State
    private var isLoading = false
    /// Decides Settings in the sidebar. Set once the profile has a type.
    @State
    private var profileType: ProfileType?
    @State
    private var newProfileStep: NewProfileStep?
    @State
    private var isShowingNoFullNotice = false

    var body: some View {
        ZStack {
            if let newProfileStep, let userSession {
                StarkfinNewProfileView(user: userSession.user, server: userSession.server, step: newProfileStep) { type in
                    self.newProfileStep = nil
                    profileType = type
                }
            } else if isShowingNoFullNotice, let userSession {
                StarkfinNoFullProfileView(user: userSession.user, server: userSession.server) {
                    userSession.user.starkfinHasSeenNoFullNotice = true
                    isShowingNoFullNotice = false
                }
            } else if let libraries, let profileType {
                // Libraries or Seerr arriving later update the tabs in place (`StarkfinTabView`). Keying
                // the view on them rebuilt the shell: every tab's stack and the open player went with it.
                StarkfinTabView(libraries: libraries, userSession: userSession, profileType: profileType, seerr: seerr)
            } else {
                ProgressView()
            }
        }
        .starkfinBackground()
        .preferredColorScheme(.dark)
        .onFirstAppear {
            resolveProfileType()
        }
        // A failed card action says so (NER-1005).
        .starkfinItemActionNotices(userSession)
        #if DEBUG
        // QA only: `-StarkfinQAExpireSession YES` acts out an expired sign-in once per launch (NER-935).
        .task {
            await StarkfinSessionExpiryNotice.expireForQAIfAsked()
        }
        #endif
        .task(id: scenePhase) {
            // Keyed on the phase, so leaving `.active` cancels any pending retry.
            guard scenePhase == .active else { return }

            await loadWithRetry()
        }
    }

    /// Migrates profiles from before profile types, then takes this profile's type, or asks a new
    /// profile to choose one.
    private func resolveProfileType() {
        StarkfinProfileStore.migrate()
        // Household profiles: accounts from before the household PIN switch keep what they ask for today,
        // quietly (owner, 15 Nov). A new sign-in has already stored its own.
        StarkfinHouseholdOpenPin.migrateAll()

        guard let user = userSession?.user else {
            profileType = .restricted
            return
        }

        if user.starkfinIsNewProfile {
            // Household profiles are never approvers (household ruling P6). A household main approves with its
            // household PIN, even before this device has a copy (NER-1006).
            newProfileStep = ProfileTypeRules.newProfileStep(
                for: user.id,
                in: StarkfinProfileStore.typeRuleSummaries,
                ownPinIDs: StarkfinProfileStore.ownPinIDs
            )
        } else {
            profileType = user.starkfinProfileType ?? .restricted
            // A Full household profile doesn't count as the TV's Full profile (household ruling P6).
            isShowingNoFullNotice = ProfileTypeRules.showsNoFullProfileNotice(
                in: StarkfinProfileStore.typeRuleSummaries,
                hasSeenNotice: user.starkfinHasSeenNoFullNotice
            )
        }
    }

    /// Loads until a load succeeds (a failure, e.g. Wi-Fi rejoining after wake, leaves `[]` showing),
    /// retrying after about 2 s and 5 s.
    private func loadWithRetry() async {
        guard !hasLoadedLibraries else {
            await recheckSeerrIfPending()
            return
        }

        await load()

        for delay in Self.retryDelays {
            guard !hasLoadedLibraries else { return }

            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }

            await load()
        }
    }

    /// Loads libraries. A failure never replaces what's shown; it shows `[]` only when nothing was.
    private func load() async {
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }
        // Seerr's check runs alongside the libraries and is capped at `SeerrClient.statusTimeout`.
        async let check = SeerrConnection.check(userSession: userSession)
        let result = await StarkfinLibrary.load(for: userSession)
        // A load cancelled by leaving `.active` is not a real failure; the next activation retries.
        if Task.isCancelled, result == nil {
            return
        }
        // The shell shows as soon as the libraries are in; Requests joins the sidebar when the check
        // answers, without moving focus or rebuilding the other tabs (`StarkfinTabView.applyPendingTabs`).
        // Waiting for both held the whole shell behind a slow Seerr (NER-864).
        let isCommitting = libraries == nil || result != nil
        if isCommitting {
            libraries = result ?? []
        }
        if result != nil {
            hasLoadedLibraries = true
        }

        let seerrCheck = await check
        guard isCommitting else { return }

        switch seerrCheck {
        case .on, .off:
            seerr = seerrCheck.connection
            isSeerrCheckPending = false

        case .pending:
            // Unanswered (cancelled, a timeout, no network): the next activation asks again,
            // unless an earlier load already found Seerr.
            isSeerrCheckPending = seerr == nil
        }
    }

    /// Runs the Seerr check once per activation while an unanswered check left it pending.
    /// A re-check that is unanswered again stays pending for the next activation; it never loops.
    private func recheckSeerrIfPending() async {
        guard isSeerrCheckPending, seerr == nil, !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        let check = await SeerrConnection.check(userSession: userSession)
        if case .pending = check {
            return
        }

        isSeerrCheckPending = false
        seerr = check.connection
    }
}
