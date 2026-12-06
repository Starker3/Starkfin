//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdOpenPin.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import Logging
import StarkfinKit
import UIKit

extension StoredValues.Keys.User {

    /// "Ask for household PIN to open this account" on this TV: "" never stored (from before the update), "on"
    /// or "off" (owner, 15 Nov). Never sent to the server.
    static func starkfinOpenPinSwitch(id: String) -> StoredValues.Key<String> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinOpenPinSwitch", default: "")
    }

    /// A PIN chosen on the sign-in screen that the server hasn't matched (fix round 1, I3).
    static func starkfinPinChosenAtSignIn(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinPinChosenAtSignIn", default: false)
    }

    /// The Yes/No question about that switch has been asked on this TV, so it's never asked again.
    static func starkfinOpenPinQuestionAsked(id: String) -> StoredValues.Key<Bool> {
        StoredValues.Keys.UserKey(ownerID: id, field: "starkfinOpenPinQuestionAsked", default: false)
    }
}

extension UserState {

    /// This TV's switch for opening a household main with its household PIN, and whether the question was asked.
    var starkfinOpenPinSwitch: OpenPinSwitch {
        get {
            let stored = StoredValues[.User.starkfinOpenPinSwitch(id: id)]
            return OpenPinSwitch(
                isOn: stored.isEmpty ? nil : stored == "on",
                questionAsked: StoredValues[.User.starkfinOpenPinQuestionAsked(id: id)]
            )
        }
        nonmutating set {
            StoredValues[.User.starkfinOpenPinSwitch(id: id)] = newValue.isOn.map { $0 ? "on" : "off" } ?? ""
            StoredValues[.User.starkfinOpenPinQuestionAsked(id: id)] = newValue.questionAsked
        }
    }

    /// A PIN chosen on the sign-in screen that the server hasn't matched yet (fix round 1, I3).
    var starkfinPinChosenAtSignIn: Bool {
        get {
            StoredValues[.User.starkfinPinChosenAtSignIn(id: id)]
        }
        nonmutating set {
            StoredValues[.User.starkfinPinChosenAtSignIn(id: id)] = newValue
        }
    }

    /// Whether the switch is on (until it's migrated, whether the account asks for a PIN to open today).
    var starkfinOpensWithPin: Bool {
        HouseholdOpenPinRules.isOn(starkfinOpenPinSwitch, asksToday: starkfinHasOwnPin)
    }

    /// A household main (its sign-in refused or not): its PIN is "the household PIN" wherever it's set, changed or
    /// asked for (owner, 15 Nov). Any other account keeps today's wording.
    var starkfinIsHouseholdMain: Bool {
        HouseholdOpenPinRules.namesHouseholdPin(
            record: StarkfinHouseholdStore.record(for: id),
            isAdministrator: data.policy?.isAdministrator == true,
            isHouseholdProfile: starkfinIsHouseholdProfile
        )
    }

    /// A household main with its switch off opens without any PIN check (owner, 15 Nov).
    var starkfinOpensWithoutPin: Bool {
        HouseholdOpenPinRules.opensWithoutPin(
            record: StarkfinHouseholdStore.record(for: id),
            isAdministrator: data.policy?.isAdministrator == true,
            isHouseholdProfile: starkfinIsHouseholdProfile,
            switchOn: starkfinOpensWithPin
        )
    }

    /// The PIN this TV holds for the account, handed to upstream's own check when the switch lets the account
    /// open without one (`SelectUserViewModel` compares a `requirePin` account's entry with it).
    var starkfinStoredPinForOpening: String {
        Container.shared.keychainService().get("\(id)-pin") ?? ""
    }

    /// The prompt for opening the account: a household main's names the household PIN.
    var starkfinOpenPinReason: String? {
        starkfinIsHouseholdMain ? HouseholdCopy.pinPrompt(name: username, household: true) : accessPolicy.authenticateReason(user: self)
    }

    /// A prompt for this account's own PIN, naming the household PIN for a household main.
    func starkfinOwnPinReason(_ reason: String) -> String {
        starkfinIsHouseholdMain ? HouseholdCopy.namingHouseholdPin(reason) : reason
    }
}

/// The household PIN is required, and the main account opens with it only when this TV's switch is on (owner,
/// 15 Nov). This asks the Yes/No question once per account on this TV, and sets a missing household PIN before
/// a change that needs it.
@MainActor
enum StarkfinHouseholdOpenPin {

    private static let logger = Logger.swiftfin()

    // MARK: Migration

    /// Accounts on this TV from before the update: one that asks for a PIN to open today keeps asking, and one
    /// that doesn't is off and is asked at its next change to profiles. Nothing is ever asked at launch.
    static func migrateAll() {
        for user in StarkfinProfileStore.users where HouseholdOpenPinRules.needsMigration(user.starkfinOpenPinSwitch) {
            user.starkfinOpenPinSwitch = HouseholdOpenPinRules.migrated(asksToday: user.starkfinHasOwnPin)
        }

        #if DEBUG
        // QA only: the question is asked again at the next change to profiles, once per launch.
        if StarkfinHouseholdQA.asksOpenQuestionAgain, !didResetQuestionForQA {
            didResetQuestionForQA = true
            for user in StarkfinProfileStore.users {
                user.starkfinOpenPinSwitch.questionAsked = false
            }
        }
        #endif
    }

    #if DEBUG
    private static var didResetQuestionForQA = false
    #endif

    // MARK: After a password sign-in

    /// Accounts signed in with their password since launch: only they are asked the question at sign-in, so an
    /// account from before the update that's still marked new isn't asked at launch (fix round 1, M3).
    private static var signedInThisLaunch: Set<String> = []

    static func noteSignIn(_ userID: String) {
        signedInThisLaunch.insert(userID)
    }

    /// After a password sign-in: Homestead's list (short timeout; no answer keeps the cache), then, for a
    /// household main, a PIN chosen on the sign-in screen that the server never matched is dropped (fix round 1,
    /// I3), so the household PIN is the only PIN and the question decides opening. Returns the step to take.
    static func afterPasswordSignIn(_ user: UserState) async -> SignInPinStep {
        await StarkfinHouseholdStore.refresh(accountID: user.id)

        let record = StarkfinHouseholdStore.record(for: user.id)
        let isAdministrator = user.data.policy?.isAdministrator == true
        let isMain = HouseholdMainPinRules.isHouseholdMain(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: user.starkfinIsHouseholdProfile
        )

        if HouseholdOpenPinRules.dropsSignInPin(isHouseholdMain: isMain, pinChosenAtSignIn: user.starkfinPinChosenAtSignIn) {
            let before = user.starkfinProfileSummary
            StarkfinProfileStore.resetPin(of: user)
            StarkfinProfileLockStore.pinRemoved(.profilePin(before))
            user.starkfinOpenPinSwitch = HouseholdOpenPinRules.atSignIn
            logger.info("A PIN chosen while signing in was dropped: the account is a household main")
        }
        user.starkfinPinChosenAtSignIn = false

        return HouseholdOpenPinRules.signInStep(
            record: record,
            isAdministrator: isAdministrator,
            isHouseholdProfile: user.starkfinIsHouseholdProfile,
            questionAsked: user.starkfinOpenPinSwitch.questionAsked,
            signedInJustNow: signedInThisLaunch.contains(user.id)
        )
    }

    /// A password sign-in that doesn't show the new-profile screen (a Full account signed in again, fix round 1,
    /// M2): the same step, and the question when it's due.
    static func askAfterSignIn(_ user: UserState, authenticationAction: LocalUserAuthenticationAction?) async {
        guard case .question = await afterPasswordSignIn(user) else { return }

        // Lets the sign-in screen finish closing first; an alert it takes with it counts as not asked (I4).
        try? await Task.sleep(for: .seconds(1))
        await askQuestion(user, context: .signIn, authenticationAction: authenticationAction)
    }

    // MARK: The question

    /// "Require household PIN to open this account on this Apple TV?" Yes or No, once. Never throws: Cancel or a
    /// check that fails leaves the switch off, with a toast saying where to turn it on.
    static func askQuestion(
        _ user: UserState,
        context: OpenQuestionContext,
        authenticationAction: LocalUserAuthenticationAction?
    ) async {
        let answer = await StarkfinAlert.choose(
            // iOS: names this iPhone or iPad, not the Apple TV (plan ruling R7).
            title: StarkfinDevice.wording(HouseholdCopy.openQuestionTitle),
            message: HouseholdCopy.openQuestionMessage,
            actions: [L10n.yes],
            cancel: L10n.no
        )

        // Not shown, taken away without an answer, or not answered in time: as No, but not asked yet, so it's
        // asked again at the next change to profiles (fix round 1, I4).
        guard answer != .notShown else {
            logger.info("The household PIN question wasn't answered")
            user.starkfinOpenPinSwitch = OpenPinSwitch(isOn: false, questionAsked: false)
            Notifications[.starkfinHouseholdDidChange].post(user.id)
            return
        }

        let householdHasPin = StarkfinHouseholdStore.record(for: user.id)?.main?.hasPin == true || user.starkfinHasPin
        setSwitch(of: user, isOn: false)

        switch HouseholdOpenPinRules.afterAnswer(answer == .action(0), householdHasPin: householdHasPin, context: context) {
        case .turnOff:
            return

        case .turnOn:
            setSwitch(of: user, isOn: true)

        case .askPinThenTurnOn:
            do {
                let confirm = {
                    try await StarkfinHouseholdMainPin.confirmMainPin(
                        user,
                        reason: HouseholdCopy.pinPrompt(name: user.username, household: true),
                        authenticationAction: authenticationAction
                    )
                }
                // The sign-in question always asks; before a change in Settings, the PIN grace applies (owner, 16 Nov).
                let confirmed: ConfirmedMainPin? = if context == .signIn {
                    try await StarkfinPinGrace.alwaysAsking(confirm)
                } else {
                    try await confirm()
                }
                switch confirmed {
                case .server?, nil:
                    // A match is stored on this TV. `nil`: the server can't check it (LAN bypass); Yes still holds.
                    setSwitch(of: user, isOn: true)
                case .thisTV?, .notAsked?:
                    // No answer from the server: left off.
                    notifyLater(nil)
                }
            } catch {
                notifyLater(starkfinIsCancellation(error) ? nil : error)
            }

        case .setPinThenTurnOn:
            do {
                _ = try await StarkfinHouseholdPinSync.setHouseholdPin(of: user, authenticationAction: authenticationAction)
                setSwitch(of: user, isOn: true)
            } catch {
                notifyLater(starkfinIsCancellation(error) ? nil : error)
            }
        }
    }

    private static func setSwitch(of user: UserState, isOn: Bool) {
        user.starkfinOpenPinSwitch = OpenPinSwitch(isOn: isOn, questionAsked: true)
        Notifications[.starkfinHouseholdDidChange].post(user.id)
    }

    private static func notifyLater(_ error: Error?) {
        // iOS: the open switch is in Settings > Household PIN here, not Settings > Security (controller ruling S10).
        let later = HouseholdCopy.openSwitchLater.replacing("Settings > Security", with: "Settings > Household PIN")
        let message = [error?.localizedDescription, later].compactMap(\.self).joined(separator: " ")
        Notifications[.starkfinHouseholdNotice].post(message)
    }

    // MARK: Before a change

    /// Before a change that needs the household PIN (rules 1 and 4): with none yet, one is set first (Homestead
    /// first), and the question is asked once. Returns the PIN just set, which then stands for the change, or
    /// `nil`, when the change asks for the PIN as usual. Throws `CancellationError` when setting it was
    /// cancelled, and the message when it couldn't be set: the change doesn't happen.
    static func prepareChange(
        by user: UserState,
        managesHousehold: Bool,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws -> String? {
        let steps = HouseholdOpenPinRules.beforeChange(
            record: StarkfinHouseholdStore.record(for: user.id),
            isAdministrator: user.data.policy?.isAdministrator == true,
            isHouseholdProfile: user.starkfinIsHouseholdProfile,
            hasLocalPin: user.starkfinHasPin,
            questionAsked: user.starkfinOpenPinSwitch.questionAsked,
            managesHousehold: managesHousehold
        )

        var newPin: String?
        if steps.setsHouseholdPin {
            newPin = try await StarkfinHouseholdPinSync.setHouseholdPin(of: user, authenticationAction: authenticationAction)
        }
        if steps.asksQuestion {
            await askQuestion(user, context: .beforeChange, authenticationAction: authenticationAction)
        }
        return newPin
    }
}

/// The one gate before a change to another profile or to this TV's protections (fix round 1, C1). A household
/// main opens without its PIN when its switch is off, so every such change asks for the household PIN here,
/// whatever the switch says (`HouseholdGateRules`). An ordinary Full profile is asked as before.
@MainActor
enum StarkfinHouseholdGate {

    /// Asks the signed-in profile, when `change` needs it. Throws a message, `CancellationError` on Cancel.
    static func confirm(_ change: ProfileChange, reason: String, authenticationAction: LocalUserAuthenticationAction?) async throws {
        // Fails closed: these changes are only reached while signed in.
        guard let manager = Container.shared.currentUserSession()?.user else { throw ErrorMessage(L10n.unknownError) }

        try await confirm(change, by: manager, reason: reason, authenticationAction: authenticationAction)
    }

    static func confirm(
        _ change: ProfileChange,
        by manager: UserState,
        reason: String,
        authenticationAction: LocalUserAuthenticationAction?
    ) async throws {
        let record = StarkfinHouseholdStore.record(for: manager.id)

        do {
            try await HouseholdGateRules.confirm(
                change,
                managerIsHouseholdMain: manager.starkfinIsHouseholdMain,
                hasLocalPin: manager.starkfinHasPin,
                serverSkipsPin: record?.main?.bypassPinOnLocalNetwork == true,
                // Signing out asks only for a household PIN that exists (owner TV test 16 Nov).
                householdHasPin: manager.starkfinHasOwnPin,
                prepare: {
                    try await StarkfinHouseholdOpenPin.prepareChange(
                        by: manager,
                        managesHousehold: false,
                        authenticationAction: authenticationAction
                    )
                },
                checkOnServer: {
                    try await StarkfinHouseholdMainPin.confirmMainPin(
                        manager,
                        reason: HouseholdCopy.namingHouseholdPin(reason),
                        authenticationAction: authenticationAction
                    )
                },
                checkThisTV: {
                    // Only reached for a household main (offline fallback), so it's asked as the household PIN too (re-review R1).
                    try await StarkfinPinLimit.confirmThisTVPin(
                        of: manager,
                        reason: HouseholdCopy.namingHouseholdPin(reason),
                        authenticationAction: authenticationAction
                    )
                },
                checkOrdinary: {
                    try await StarkfinPinLimit.confirmOwnPin(of: manager, reason: reason, authenticationAction: authenticationAction)
                }
            )
        } catch let failure as HouseholdPinFailure {
            throw ErrorMessage(failure.message)
        }
    }
}

/// A plain tvOS alert over whatever is showing, for questions asked from outside a view (the household PIN
/// question, the household PIN's explanation). Menu is the cancel button.
@MainActor
enum StarkfinAlert {

    /// Resumes the caller exactly once, whichever comes first: an action, the alert going away without one, or
    /// the timeout (fix round 1, I4).
    @MainActor
    private final class Once {
        private var continuation: CheckedContinuation<Choice, Never>?
        private var result: Choice?

        var isFinished: Bool {
            result != nil
        }

        func wait() async -> Choice {
            if let result {
                return result
            }
            return await withCheckedContinuation { continuation = $0 }
        }

        func finish(_ value: Choice) {
            guard result == nil else { return }

            result = value
            continuation?.resume(returning: value)
            continuation = nil
        }
    }

    enum Choice: Equatable {
        case action(Int)
        case cancelled
        /// Nothing showed the alert, it went away without an answer, or nobody answered in time.
        case notShown
    }

    /// How long a question waits for an answer before it's treated as not shown.
    private static let timeout: Duration = .seconds(600)

    /// The chosen action, `cancel`, or `notShown`: nothing could show the alert, it was taken away without an
    /// answer (a screen closing under it, or a refused presentation), or the timeout passed. The caller always
    /// resumes.
    static func choose(title: String, message: String?, actions: [String], cancel: String) async -> Choice {
        // A screen still arriving (the sign-in closing) can't present: wait briefly for it.
        var presenter = topmostController()
        for _ in 0 ..< 20 where presenter == nil {
            try? await Task.sleep(for: .milliseconds(150))
            presenter = topmostController()
        }
        guard let presenter else { return .notShown }

        let once = Once()
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for (index, action) in actions.enumerated() {
            alert.addAction(UIAlertAction(title: action, style: .default) { _ in
                MainActor.assumeIsolated { once.finish(.action(index)) }
            })
        }
        alert.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in
            MainActor.assumeIsolated { once.finish(.cancelled) }
        })

        presenter.present(alert, animated: true)

        // Watches for the alert going away without an answer. An action's handler runs as the alert closes, so
        // it's only "gone" after it has been off screen for a while.
        let watch = Task { @MainActor in
            let deadline = ContinuousClock.now.advanced(by: timeout)
            var goneChecks = 0
            while !once.isFinished {
                try? await Task.sleep(for: .milliseconds(500))
                guard !once.isFinished else { break }

                if ContinuousClock.now >= deadline {
                    alert.dismiss(animated: true)
                    once.finish(.notShown)
                } else if alert.presentingViewController == nil {
                    goneChecks += 1
                    if goneChecks >= 3 {
                        once.finish(.notShown)
                    }
                } else {
                    goneChecks = 0
                }
            }
        }

        let choice = await once.wait()
        watch.cancel()
        return choice
    }

    private static func topmostController() -> UIViewController? {
        var controller = UIApplication.shared
            .connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?
            .rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        guard let controller, !controller.isBeingDismissed, !controller.isBeingPresented else { return nil }

        return controller
    }
}
