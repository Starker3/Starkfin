//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

import SwiftUI

struct LocalUserAuthenticationAction {

    let action: (LocalUserAccessPolicy, String?) async throws -> EvaluatedLocalUserAccessPolicy

    func callAsFunction(
        policy: LocalUserAccessPolicy,
        reason: String?
    ) async throws -> EvaluatedLocalUserAccessPolicy {
        try await action(policy, reason)
    }
}

extension EnvironmentValues {

    @Entry
    var localUserAuthenticationAction: LocalUserAuthenticationAction? = nil
}

struct WithLocalUserAuthentication<Content: View>: View {

    private struct PinRequest: Identifiable {
        let id: UUID
        let reason: String?
        let continuation: CheckedContinuation<String, Error>
        #if os(tvOS)
        // Starkfin: the prompt submits once it has this many digits.
        var expectedLength: Int?
        // Starkfin: a checked prompt decides at each length instead (the profile lock, NER-935).
        var entryCheck: StarkfinPinEntryCheck?
        #endif
    }

    @State
    private var pinRequest: PinRequest?

    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private func handlePinAuthentication(reason: String?) async throws -> String {
        try Task.checkCancellation()
        let requestID = UUID()
        let pin: String = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled, pinRequest == nil else {
                    continuation.resume(throwing: CancellationError())
                    return
                }

                pinRequest = PinRequest(id: requestID, reason: reason, continuation: continuation)
                #if os(tvOS)
                // Starkfin: a PIN of known length submits on its last digit (`StarkfinPinPrompt`).
                pinRequest?.expectedLength = StarkfinPinPrompt.current?.expectedLength
                // Starkfin: the unlock prompt checks each candidate length (NER-935).
                pinRequest?.entryCheck = StarkfinPinPrompt.current?.entryCheck
                #endif
            }
        } onCancel: {
            Task { @MainActor in
                completePinAuthentication(.failure(CancellationError()), requestID: requestID)
            }
        }

        try Task.checkCancellation()
        return pin
    }

    private func completePinAuthentication(_ result: Result<String, Error>, requestID: UUID?) {
        guard let request = pinRequest, request.id == requestID else { return }

        pinRequest = nil
        request.continuation.resume(with: result)
    }

    private func handleDeviceAuthentication(reason: String?) async throws {
        #if os(iOS)
        let context = LAContext()
        try context.canEvaluatePolicy(.deviceOwnerAuthentication)
        try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason ?? "")
        #else
        throw ErrorMessage(L10n.deviceAuthFailed)
        #endif
    }

    private func handleAuthentication(
        policy: LocalUserAccessPolicy,
        reason: String?
    ) async throws -> EvaluatedLocalUserAccessPolicy {
        switch policy {
        case .none:
            return Empty()

        case .requireDeviceAuthentication:
            try await handleDeviceAuthentication(reason: reason)
            return Empty()

        case .requirePin:
            #if os(tvOS)
            // Starkfin: a new PIN is asked for twice.
            let pin = try await starkfinPin(reason: reason)
            #else
            let pin = try await handlePinAuthentication(reason: reason)
            #endif
            guard (4 ... 30).contains(pin.count) else {
                throw ErrorMessage(L10n.invalidPin)
            }

            #if os(tvOS)
            // Starkfin: PINs are digits only.
            guard pin.allSatisfy(\.isStarkfinPinDigit) else {
                throw ErrorMessage(L10n.invalidPin)
            }

            #endif

            return PinEvaluatedUserAccessPolicy(pin: pin, pinHint: nil)
        }
    }

    var body: some View {
        content
            .environment(
                \.localUserAuthenticationAction,
                .init(action: handleAuthentication)
            )
            #if os(tvOS)
            // Starkfin: passes the PIN's length for auto-submit, and the unlock prompt's check (NER-935).
            .pinEntry(
                isPresented: .constant(pinRequest != nil),
                requestID: pinRequest?.id,
                reason: pinRequest?.reason,
                expectedLength: pinRequest?.expectedLength,
                entryCheck: pinRequest?.entryCheck,
                completion: { [requestID = pinRequest?.id] result in
                    completePinAuthentication(result, requestID: requestID)
                }
            )
            // Starkfin: a phone's profile switch request closes an open prompt as Back would, so its own PIN can be
            // asked (NER-1026, controller ruling C7).
            .onReceive(Notifications[.starkfinCloseOpenPinPrompt].publisher) { _ in
                completePinAuthentication(.failure(CancellationError()), requestID: pinRequest?.id)
            }
            #else
            .pinEntry(
                isPresented: .constant(pinRequest != nil),
                requestID: pinRequest?.id,
                reason: pinRequest?.reason,
                completion: { [requestID = pinRequest?.id] result in
                    completePinAuthentication(result, requestID: requestID)
                }
            )
            #endif
            .onDisappear {
                completePinAuthentication(.failure(CancellationError()), requestID: pinRequest?.id)
            }
    }
}

#if os(tvOS)
extension WithLocalUserAuthentication {

    /// Starkfin: a new PIN (`StarkfinPinPrompt.new`) is asked for twice, with prompts naming the step,
    /// and only returned when both entries match. Any other PIN is asked for once with `reason`.
    private func starkfinPin(reason: String?) async throws -> String {
        guard case let .new(title) = StarkfinPinPrompt.current else {
            return try await handlePinAuthentication(reason: reason)
        }

        let pin = try await handlePinAuthentication(reason: title ?? PinRules.newPinPrompt)
        let confirmation = try await handlePinAuthentication(reason: PinRules.confirmPrompt)

        guard PinRules.confirmationMatches(pin, confirmation) else {
            throw ErrorMessage(PinRules.mismatchMessage)
        }

        return pin
    }
}
#endif
