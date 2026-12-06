//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import LocalAuthentication
import StarkfinKit
import SwiftUI

/// Starkfin for iOS: provides `localUserAuthenticationAction` with Starkfin's PIN prompt (`StarkfinPinPad`), as
/// upstream's `WithLocalUserAuthentication` does with its alert. It mirrors that view's tvOS branch
/// (`Shared/Components/WithLocalUserAuthentication.swift`):
/// - the prompt follows `StarkfinPinPrompt.current`: a known length submits on its last digit, a checked prompt
///   decides digit by digit, and a new PIN is asked for twice and returned only when both entries match;
/// - a PIN is 4 to 30 ASCII digits.
///
/// A page's environment doesn't reach pages pushed after it, and a sheet can't open over another sheet's prompt,
/// so the app root, every sheet and every pushed page that asks for a PIN wraps its content in one (plan ruling
/// R11). No PIN is ever logged.
struct StarkfinPinHost<Content: View>: View {

    private struct Request: Identifiable {
        let id: UUID
        let reason: String?
        let isNewPin: Bool
        let expectedLength: Int?
        let entryCheck: StarkfinPinEntryCheck?
        let continuation: CheckedContinuation<String, Error>
    }

    /// The sheet's state: the next prompt waits until the last sheet has finished closing, and a request whose
    /// sheet never appears is cancelled.
    private final class SheetState {
        var isOpen = false
        var requestID: UUID?
        var didAppear = false
    }

    @State
    private var request: Request?
    @State
    private var sheetState = SheetState()

    private let content: Content
    private let isRoot: Bool

    /// - Parameter isRoot: the app-root host, whose action `StarkfinRootPinAction` keeps for prompts that outlive
    ///   the sheet that began them.
    init(isRoot: Bool = false, @ViewBuilder content: () -> Content) {
        self.isRoot = isRoot
        self.content = content()
    }

    var body: some View {
        content
            .environment(\.localUserAuthenticationAction, .init(action: authenticate))
            .onAppear {
                if isRoot {
                    StarkfinRootPinAction.action = .init(action: authenticate)
                }
            }
            .sheet(item: Binding(
                get: { request },
                set: { newValue in
                    // SwiftUI closed the sheet by itself: that ends the request like Cancel, so no caller waits for ever.
                    if newValue == nil {
                        complete(.failure(CancellationError()), requestID: request?.id)
                    }
                }
            ), onDismiss: {
                sheetState.isOpen = false
            }) { request in
                StarkfinPinPad(
                    reason: request.reason,
                    isNewPin: request.isNewPin,
                    expectedLength: request.expectedLength,
                    entryCheck: request.entryCheck,
                    completion: { result in
                        complete(result, requestID: request.id)
                    },
                    onPresented: {
                        if sheetState.requestID == request.id {
                            sheetState.didAppear = true
                        }
                    }
                )
                .interactiveDismissDisabled()
            }
            .onDisappear {
                complete(.failure(CancellationError()), requestID: request?.id)
            }
    }

    private func authenticate(policy: LocalUserAccessPolicy, reason: String?) async throws -> EvaluatedLocalUserAccessPolicy {
        switch policy {
        case .none:
            return Empty()

        case .requireDeviceAuthentication:
            let context = LAContext()
            try context.canEvaluatePolicy(.deviceOwnerAuthentication)
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason ?? "")
            return Empty()

        case .requirePin:
            let pin = try await pin(reason: reason)
            guard (4 ... 30).contains(pin.count), pin.allSatisfy({ ("0" ... "9").contains($0) }) else {
                throw ErrorMessage(L10n.invalidPin)
            }

            return PinEvaluatedUserAccessPolicy(pin: pin, pinHint: nil)
        }
    }

    /// A new PIN (`StarkfinPinPrompt.new`) is asked for twice, with prompts naming the step, and returned only when
    /// both entries match. Any other PIN is asked for once with `reason`.
    private func pin(reason: String?) async throws -> String {
        guard case let .new(title) = StarkfinPinPrompt.current else {
            return try await ask(reason: reason)
        }

        let pin = try await ask(reason: title ?? PinRules.newPinPrompt)
        let confirmation = try await ask(reason: PinRules.confirmPrompt)

        guard PinRules.confirmationMatches(pin, confirmation) else {
            throw ErrorMessage(PinRules.mismatchMessage)
        }

        return pin
    }

    @MainActor
    private func ask(reason: String?) async throws -> String {
        // Wait for the last sheet to finish closing (its `onDismiss`), up to 2 s.
        var waited = 0
        while sheetState.isOpen, waited < 40 {
            try await Task.sleep(for: .milliseconds(50))
            waited += 1
        }
        try Task.checkCancellation()

        let prompt = StarkfinPinPrompt.current
        let requestID = UUID()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled, request == nil else {
                    continuation.resume(throwing: CancellationError())
                    return
                }

                request = Request(
                    id: requestID,
                    reason: reason,
                    isNewPin: prompt?.isNew ?? false,
                    expectedLength: prompt?.expectedLength,
                    entryCheck: prompt?.entryCheck,
                    continuation: continuation
                )
                sheetState.isOpen = true
                sheetState.requestID = requestID
                sheetState.didAppear = false

                // The sheet can fail to present (the presenter shows another sheet or the player): without
                // an acknowledgement the request is cancelled, and the host is free for the next prompt.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))

                    guard request?.id == requestID, !sheetState.didAppear else { return }

                    sheetState.isOpen = false
                    complete(.failure(CancellationError()), requestID: requestID)
                }
            }
        } onCancel: {
            Task { @MainActor in
                complete(.failure(CancellationError()), requestID: requestID)
            }
        }
    }

    private func complete(_ result: Result<String, Error>, requestID: UUID?) {
        guard let current = request, current.id == requestID else { return }

        request = nil
        current.continuation.resume(with: result)
    }
}

/// Starkfin for iOS: the app-root host's PIN action. A question asked after a sheet has closed (the household
/// open-PIN question after sign-in) can't use that sheet's host, which has gone, so it uses this one.
enum StarkfinRootPinAction {

    @MainActor
    static var action: LocalUserAuthenticationAction?
}

private extension StarkfinPinPrompt {

    /// A new PIN being set: its prompt may give the total, which is always 4 (final fix round B2).
    var isNew: Bool {
        if case .new = self {
            return true
        }
        return false
    }
}
