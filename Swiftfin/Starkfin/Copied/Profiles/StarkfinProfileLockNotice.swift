//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinProfileLockNotice.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Combine
import Get
import StarkfinKit
import SwiftUI

extension Notifications.Key {

    /// A play link for another profile was refused while a profile is locked. The payload is the locked
    /// profile's name.
    static var starkfinProfileLockRefusedLink: Key<String> {
        Key("starkfinProfileLockRefusedLink")
    }

    /// Removing the Lock PIN or a Full profile's PIN turned PIN to leave off. The payload is the notice.
    static var starkfinPinToLeaveTurnedOff: Key<String> {
        Key("starkfinPinToLeaveTurnedOff")
    }

    /// Household profiles: a message about the household that mustn't block the screen. The payload is the
    /// message.
    static var starkfinHouseholdNotice: Key<String> {
        Key("starkfinHouseholdNotice")
    }

    /// A play link's item isn't available to the profile (NER-946). The payload is the notice.
    static var starkfinPlayLinkUnavailable: Key<String> {
        Key("starkfinPlayLinkUnavailable")
    }
}

/// The profile lock's notices (NER-935): a refused play link (ruling R6), and PIN to leave turned off when a
/// PIN is removed (owner, 13 Nov evening). The app's own toast, up long enough to read, then gone by itself.
enum StarkfinProfileLockNotice {

    static let duration: TimeInterval = 5

    static func postRefusedLink(_ lock: ProfileLock?) {
        guard let lock, let user = StarkfinProfileLockStore.lockedUser(lock) else { return }

        Notifications[.starkfinProfileLockRefusedLink].post(user.username)
    }
}

private struct StarkfinProfileLockNoticeModifier: ViewModifier {

    @Toaster
    private var toaster

    func body(content: Content) -> some View {
        content
            .onNotification(.starkfinProfileLockRefusedLink) { username in
                toaster.present(
                    ProfileLockRules.refusedLinkNotice(lockedUsername: username),
                    systemName: "lock.fill",
                    duration: StarkfinProfileLockNotice.duration
                )
            }
            .onNotification(.starkfinPinToLeaveTurnedOff) { notice in
                toaster.present(notice, systemName: "lock.open.fill", duration: StarkfinProfileLockNotice.duration)
            }
            .onNotification(.starkfinHouseholdNotice) { notice in
                toaster.present(notice, systemName: "person.2.fill", duration: StarkfinProfileLockNotice.duration)
            }
            // A leftover PIN that isn't 4 digits was just used (NER-1041): longer, as it says what to do.
            .onNotification(.starkfinLegacyPinNotice) { notice in
                toaster.present(notice, systemName: "exclamationmark.lock.fill", duration: StarkfinLegacyPin.noticeDuration)
            }
            .onNotification(.starkfinPlayLinkUnavailable) { notice in
                toaster.present(notice, systemName: "eye.slash", duration: StarkfinProfileLockNotice.duration)
            }
    }
}

/// A card's Mark watched, Favourite, Media Info or Play that failed (NER-1005). Those actions send their errors to the
/// session's `itemActionErrors`, which nothing showed. The notice is in plain words (`ItemActionNotice`), and the
/// app's toast shows one message at a time, so failures arriving together replace each other rather than pile up.
private struct StarkfinItemActionNoticeModifier: ViewModifier {

    @Toaster
    private var toaster

    let userSession: UserSession?

    // One branch, so the content keeps one identity: an `if let` here would rebuild everything under it if the
    // session ever went between nil and a value (final audit FIN-08).
    func body(content: Content) -> some View {
        content
            .onReceive(userSession?.itemActionErrors.eraseToAnyPublisher() ?? Combine.Empty().eraseToAnyPublisher()) { error in
                var statusCode: Int?
                if case let APIError.unacceptableStatusCode(code) = error {
                    statusCode = code
                }
                guard let notice = ItemActionNotice.message(for: error, statusCode: statusCode) else { return }

                toaster.present(
                    notice,
                    systemName: "exclamationmark.triangle.fill",
                    duration: StarkfinProfileLockNotice.duration
                )
            }
    }
}

extension View {

    /// Shows the profile lock's notices, and a play link's (NER-946). Applied once, at the signed-in/signed-out root.
    func starkfinProfileLockNotices() -> some View {
        modifier(StarkfinProfileLockNoticeModifier())
    }

    /// Shows a notice when a card's action fails (NER-1005). Applied once, at the signed-in root, which is rebuilt
    /// for each profile, so it always listens to the current session.
    func starkfinItemActionNotices(_ userSession: UserSession?) -> some View {
        modifier(StarkfinItemActionNoticeModifier(userSession: userSession))
    }
}
