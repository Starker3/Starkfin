//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import FactoryKit
import SwiftUI

/// The step right after a profile is added (profile types spec): the first profile on the TV is Full
/// and is offered a PIN; any later one chooses Full or Restricted. A Full choice is approved with the
/// PIN of an existing Full profile, if any Full profile has one.
struct StarkfinNewProfileView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @FocusState
    private var focusedButton: ProfileType?
    @FocusState
    private var isSetPinFocused: Bool
    /// Not now, or Continue when the first profile already has a PIN.
    @FocusState
    private var isNotNowFocused: Bool

    @State
    private var error: Error?
    @State
    private var isChoosingApprover = false
    /// Household profiles: what this sign-in shows about the household PIN, once Homestead has answered (owner,
    /// 15 Nov). `nil` while asking.
    @State
    private var householdStep: SignInPinStep?

    let user: UserState
    let server: ServerState
    let step: NewProfileStep
    let onFinish: (ProfileType) -> Void

    var body: some View {
        VStack(spacing: 56) {
            VStack(spacing: 24) {
                StarkfinAvatar(user: user, server: server, size: 160)

                Text(user.username)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundStyle(StarkfinTheme.text)
            }

            if let householdStep {
                switch step {
                case let .firstProfile(hasPin):
                    if householdStep == .asToday {
                        firstProfile(hasPin: hasPin)
                    } else {
                        // A household main: no offer to set a PIN. The household PIN is set, or asked for, by the
                        // question, or at its next change to profiles (owner, 15 Nov).
                        firstProfile(hasPin: user.starkfinHasOwnPin, offersPin: false)
                    }

                case let .chooseType(approval):
                    chooseType(approval: approval)
                }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .starkfinBackground()
        .errorMessage($error)
        .task {
            await checkHousehold()
        }
    }

    // MARK: - Household PIN (owner, 15 Nov)

    /// After a password sign-in: Homestead's list, with its short timeout, then the household main's Yes/No
    /// question about opening with the household PIN, once (`StarkfinHouseholdOpenPin.afterPasswordSignIn`). The
    /// step shows first, so the screen never waits on the question (fix round 1, I4). An ordinary account, one
    /// that isn't a household yet, or no answer goes on as today.
    private func checkHousehold() async {
        let step = await StarkfinHouseholdOpenPin.afterPasswordSignIn(user)
        householdStep = step

        if case .question = step {
            await StarkfinHouseholdOpenPin.askQuestion(user, context: .signIn, authenticationAction: authenticationAction)
        }
    }

    // MARK: - First profile

    /// `hasPin`: a PIN was chosen while signing in, so only Continue is offered (review N4). Set a PIN
    /// would replace it without asking for it. `offersPin` is false for a household main (owner, 15 Nov).
    private func firstProfile(hasPin: Bool, offersPin: Bool = true) -> some View {
        VStack(spacing: 56) {
            Text(.init(ProfileTypeRules.firstProfileMessage(hasPin: hasPin)))
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(StarkfinTheme.text)
                .frame(maxWidth: 1100)

            HStack(spacing: 40) {
                if hasPin || !offersPin {
                    Button {
                        finish(.full)
                    } label: {
                        Label("Continue", systemImage: "arrow.right")
                    }
                    .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isNotNowFocused, isProminent: true))
                    .focused($isNotNowFocused)
                } else {
                    Button {
                        setPin()
                    } label: {
                        Label("Set a PIN", systemImage: "lock.fill")
                    }
                    .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isSetPinFocused, isProminent: true))
                    .focused($isSetPinFocused)

                    Button {
                        finish(.full)
                    } label: {
                        Label("Not now", systemImage: "arrow.right")
                    }
                    .labelStyle(StarkfinActionLabelStyle(shape: .pill, isFocused: isNotNowFocused))
                    .focused($isNotNowFocused)
                }
            }
            .buttonStyle(StarkfinPressableButtonStyle())
        }
    }

    /// Upstream's PIN prompt (4 digits, asked twice) and Security's storage. My profile changes it later.
    private func setPin() {
        Task { @MainActor in
            do {
                guard let authenticationAction else { return }

                let evaluatedPolicy = try await authenticationAction(
                    policy: .requirePin,
                    reason: nil,
                    pinPrompt: .new()
                )
                guard let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin else { return }

                // Household profiles: only an account that isn't a household main is offered this (owner, 15 Nov),
                // so it's this TV's PIN, as before (rule 1). Its switch follows it, so it keeps opening with it if
                // it becomes a household.
                try await StarkfinHouseholdPinSync.changeMainPin(
                    user,
                    confirmed: .notAsked,
                    newPin: pin,
                    authenticationAction: authenticationAction
                ) {
                    try LocalUserSecurityViewModel().set(newPolicy: .requirePin, newPin: pin, newPinHint: "")
                    if !user.starkfinIsHouseholdMain {
                        user.starkfinOpenPinSwitch = HouseholdOpenPinRules.afterOrdinaryPinChange(user.starkfinOpenPinSwitch, hasPin: true)
                    }
                }
                UIDevice.feedback(.success)

                finish(.full)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    // MARK: - Choose a type

    private func chooseType(approval: FullProfileApproval) -> some View {
        VStack(spacing: 40) {
            Text("Choose a profile type")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundStyle(StarkfinTheme.text)

            HStack(spacing: 48) {
                typeButton(.full, approval: approval)
                typeButton(.restricted, approval: approval)
            }
            .defaultFocus($focusedButton, ProfileType.default)

            Text(approval == .notNeeded ? ProfileTypeRules
                .noApprovalNotice : "A Full profile must approve a new Full profile with its PIN.")
                .font(.callout)
                .foregroundStyle(StarkfinTheme.dimText)
        }
        .confirmationDialog("Approve as…", isPresented: $isChoosingApprover, titleVisibility: .visible) {
            let approverList = approvers(approval)
            // Two Full profiles with the same username on different servers get the server's name, or its
            // address when the names match too (NER-797 N8).
            let labels = ProfileTypeRules.approverLabels(approverList.map { approver in
                let server = StoredValues[.Server.servers].first { $0.id == approver.serverID }
                return .init(username: approver.username, serverName: server?.name, serverAddress: server?.currentURL.host())
            })

            ForEach(Array(zip(approverList, labels)), id: \.0.id) { approver, label in
                Button(label) {
                    approve(as: approver)
                }
            }

            Button(L10n.cancel, role: .cancel) {}
        }
    }

    private func typeButton(_ type: ProfileType, approval: FullProfileApproval) -> some View {
        let isFocused = focusedButton == type

        return Button {
            choose(type, approval: approval)
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                Text(type.title)
                    .font(.title3)
                    .fontWeight(.semibold)

                Text(type.summary)
                    .font(.callout)
                    .foregroundStyle(isFocused ? Color.black.opacity(0.7) : StarkfinTheme.dimText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isFocused ? Color.black : StarkfinTheme.text)
            .padding(40)
            .frame(width: 560, height: 260, alignment: .topLeading)
            .background(
                isFocused ? Color.white : StarkfinTheme.surface,
                in: RoundedRectangle(cornerRadius: StarkfinTheme.largeRadius)
            )
            .scaleEffect(isFocused ? 1.05 : 1)
            .animation(.easeOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(StarkfinPressableButtonStyle())
        .focused($focusedButton, equals: type)
    }

    private func approvers(_ approval: FullProfileApproval) -> [UserState] {
        guard case let .pin(approverIDs) = approval else { return [] }

        let users = StarkfinProfileStore.users
        return approverIDs.compactMap { id in users.first { $0.id == id } }
    }

    private func choose(_ type: ProfileType, approval: FullProfileApproval) {
        guard type == .full else {
            finish(type)
            return
        }

        #if DEBUG
        // QA only: a test account becomes Full without another profile's PIN (fix round 1 QA).
        if StarkfinHouseholdQA.fullWithoutApproval {
            finish(.full)
            return
        }
        #endif

        if approval.needsApproverChoice {
            isChoosingApprover = true
        } else if let approver = approvers(approval).first {
            approve(as: approver)
        } else if approval == .notNeeded {
            finish(.full)
        } else {
            // The approvers have gone: fail closed rather than grant Full without a PIN.
            UIDevice.feedback(.error)
            error = ErrorMessage("No Full profile is available to approve this.")
        }
    }

    /// `approver`'s PIN, which submits at its stored length, checked like `SelectUserViewModel` does.
    /// Wrong PINs count towards the approver's own wrong-PIN limit, the same one as Who's Watching (review N8).
    private func approve(as approver: UserState) {
        Task { @MainActor in
            do {
                guard let authenticationAction else { return }

                // Starkfin household profiles: a household main account's PIN is checked on the server (owner,
                // 15 Nov).
                if try await StarkfinHouseholdMainPin.confirmIfFollowsServer(
                    approver,
                    reason: "Enter \(approver.username)'s PIN to approve a Full profile",
                    authenticationAction: authenticationAction
                ) != nil {
                    UIDevice.feedback(.success)
                    finish(.full)
                    return
                }

                try StarkfinPinLimit.checkNotLockedOut(approver)

                let evaluatedPolicy = try await authenticationAction(
                    policy: .requirePin,
                    reason: approver.starkfinOwnPinReason("Enter \(approver.username)'s PIN to approve a Full profile"),
                    pinPrompt: .existing(approver)
                )
                let pin = (evaluatedPolicy as? PinEvaluatedUserAccessPolicy)?.pin

                try StarkfinPinLimit.verify(
                    pin,
                    storedPin: Container.shared.keychainService().get("\(approver.id)-pin"),
                    for: approver
                )
                // A leftover PIN that isn't 4 digits says so, naming its profile (NER-1041).
                StarkfinLegacyPin.usedPin(pin, of: approver)

                UIDevice.feedback(.success)
                finish(.full)
            } catch is CancellationError {
                return
            } catch {
                UIDevice.feedback(.error)
                self.error = error
            }
        }
    }

    private func finish(_ type: ProfileType) {
        user.starkfinProfileType = type
        user.starkfinIsNewProfile = false
        onFinish(type)
    }
}
