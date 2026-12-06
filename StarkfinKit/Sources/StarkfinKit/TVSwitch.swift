//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// The TV profile switch (NER-1026; Homestead 1.0.4). A household's main account asks Homestead to switch one of its
// household's TVs to the phone's profile (`POST remote/sessions/{id}/switch`). Homestead tells the TV with Jellyfin's
// `SendString` general command; the TV confirms the request with Homestead before acting (`GET remote/switch/{id}`),
// reports its state, and redeems an approval when the household PIN was typed on the phone. Anyone who can send the TV
// commands can send the text, so the TV acts only on what Homestead confirms.

/// A switch request's state on Homestead: `Sent` → `WaitingForPin` → `Approved` → `Switched`, or `Declined`; an
/// expired request is forgotten (60 s).
public enum TVSwitchState: String, Equatable, Sendable, CaseIterable {

    case sent = "Sent"
    case waitingForPin = "WaitingForPin"
    case approved = "Approved"
    case switched = "Switched"
    case declined = "Declined"
    /// Read-only: Homestead names a request that ran out `Expired`. The phone and TV treat it as failed (controller ruling C1).
    case expired = "Expired"

    /// Homestead's name for the state, in any case; `nil` for a name this app doesn't know (plan ruling T10).
    public init?(homestead text: String) {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let state = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(wanted) == .orderedSame }) else {
            return nil
        }

        self = state
    }
}

/// The two texts Homestead sends a TV as `SendString` (plan ruling T1).
public enum TVSwitchMessage: Equatable, Sendable {

    /// "Switch to the request's profile": confirm it with Homestead first.
    case switchProfile(requestID: String)
    /// "The household PIN was typed on the phone": redeem it, then switch without asking.
    case switchApproved(requestID: String)

    public static let switchProfilePrefix = "starkfin:switch-profile:v1:"
    public static let switchApprovedPrefix = "starkfin:switch-approved:v1:"
    public static let maxRequestIDLength = 64

    /// `nil` for any other text, or a malformed request id.
    public static func parse(_ text: String) -> TVSwitchMessage? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.hasPrefix(switchProfilePrefix) {
            let id = String(text.dropFirst(switchProfilePrefix.count))
            return isValidRequestID(id) ? .switchProfile(requestID: id) : nil
        }
        if text.hasPrefix(switchApprovedPrefix) {
            let id = String(text.dropFirst(switchApprovedPrefix.count))
            return isValidRequestID(id) ? .switchApproved(requestID: id) : nil
        }
        return nil
    }

    /// The text from a `SendString` command's arguments: Jellyfin's `String`, its key in any case.
    public static func parse(arguments: [String: String]?) -> TVSwitchMessage? {
        guard let arguments else { return nil }

        let text = arguments["String"]
            ?? arguments.first { $0.key.caseInsensitiveCompare("String") == .orderedSame }?.value

        return text.flatMap(parse)
    }

    /// 1 to 64 ASCII letters, digits or hyphens: safe in a URL path as it is.
    public static func isValidRequestID(_ id: String) -> Bool {
        (1 ... maxRequestIDLength).contains(id.count)
            && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    public var requestID: String {
        switch self {
        case let .switchProfile(requestID), let .switchApproved(requestID):
            requestID
        }
    }

    public var text: String {
        switch self {
        case let .switchProfile(requestID):
            Self.switchProfilePrefix + requestID
        case let .switchApproved(requestID):
            Self.switchApprovedPrefix + requestID
        }
    }
}

/// `POST remote/sessions/{id}/switch`'s answer (`202`).
public struct TVSwitchTicket: Decodable, Equatable, Sendable {

    public var requestID: String
    /// Kept as Homestead wrote it; neither app relies on it (plan ruling T10).
    public var expiresAt: String?

    public init(requestID: String, expiresAt: String? = nil) {
        self.requestID = requestID
        self.expiresAt = expiresAt
    }

    /// Read with `HomesteadJSON`, which lowers the first letter of each key.
    private enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
        case expiresAt
    }
}

/// `GET remote/switch/{id}`: a request as Homestead holds it. Answered only to the request's TV or the phone that made it.
public struct TVSwitchStatus: Decodable, Equatable, Sendable {

    /// `nil` when Homestead names a state this app doesn't know.
    public var state: TVSwitchState?
    public var targetProfileID: String?
    public var targetProfileName: String?
    public var deviceID: String?
    public var expiresAt: String?

    public init(
        state: TVSwitchState?,
        targetProfileID: String? = nil,
        targetProfileName: String? = nil,
        deviceID: String? = nil,
        expiresAt: String? = nil
    ) {
        self.state = state
        self.targetProfileID = targetProfileID
        self.targetProfileName = targetProfileName
        self.deviceID = deviceID
        self.expiresAt = expiresAt
    }

    private enum CodingKeys: String, CodingKey {
        case state
        case targetProfileID = "targetProfileId"
        case targetProfileName
        case deviceID = "deviceId"
        case expiresAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.state = try container.decodeIfPresent(String.self, forKey: .state).flatMap(TVSwitchState.init(homestead:))
        self.targetProfileID = try container.decodeIfPresent(String.self, forKey: .targetProfileID)
        self.targetProfileName = try container.decodeIfPresent(String.self, forKey: .targetProfileName)
        self.deviceID = try container.decodeIfPresent(String.self, forKey: .deviceID)
        self.expiresAt = try container.decodeIfPresent(String.self, forKey: .expiresAt)
    }
}

/// `POST remote/sessions/{id}/switch`: the phone's own user id (Homestead allows only that).
public struct TVSwitchRequestBody: Encodable, Equatable, Sendable {

    public var profileID: String

    public init(profileID: String) {
        self.profileID = profileID
    }

    private enum CodingKeys: String, CodingKey {
        case profileID = "ProfileId"
    }
}

/// `POST remote/switch/{id}/state`: what the TV reports. The TV reports only `WaitingForPin`, `Switched` or `Declined`;
/// the type takes any state, and Homestead refuses the others (`400`).
public struct TVSwitchStateBody: Encodable, Equatable, Sendable {

    public var state: String

    public init(state: TVSwitchState) {
        self.state = state.rawValue
    }

    private enum CodingKeys: String, CodingKey {
        case state = "State"
    }
}

/// `POST remote/switch/{id}/pin`: the household PIN typed on the phone. Never logged.
public struct TVSwitchPinBody: Encodable, Equatable, Sendable {

    public var pin: String

    public init(pin: String) {
        self.pin = pin
    }

    private enum CodingKeys: String, CodingKey {
        case pin = "Pin"
    }
}

/// Homestead's switch routes, beside the household remote.
public enum TVSwitchAPI {

    public static let remotePath = HomesteadAPI.basePath + "remote/"

    /// Ids go into the path as they are when they're ASCII letters, digits and hyphens.
    private static let pathCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))

    public static func requestPath(sessionID: String) -> String {
        remotePath + "sessions/" + encoded(sessionID) + "/switch"
    }

    public static func statusPath(requestID: String) -> String {
        remotePath + "switch/" + encoded(requestID)
    }

    public static func statePath(requestID: String) -> String {
        statusPath(requestID: requestID) + "/state"
    }

    public static func pinPath(requestID: String) -> String {
        statusPath(requestID: requestID) + "/pin"
    }

    public static func redeemPath(requestID: String) -> String {
        statusPath(requestID: requestID) + "/redeem"
    }

    private static func encoded(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: pathCharacters) ?? id
    }
}

/// The TV as a switch request finds it.
public struct TVSwitchContext: Equatable, Sendable {

    /// This TV's Jellyfin device id.
    public var deviceID: String
    /// The profile signed in on the TV.
    public var currentUserID: String
    /// The request's profile is stored on this TV, on the signed-in server.
    public var isTargetStored: Bool
    /// A profile lock is in force: leaving asks for a parent's PIN or the Lock PIN.
    public var isLocked: Bool
    /// Opening the target account on Who's Watching would ask for its PIN (`HouseholdOpenPinRules.asksPinOnOpen`).
    public var targetAsksPin: Bool
    /// The TV can show a PIN prompt (its root's prompt is ready).
    public var canAsk: Bool

    public init(
        deviceID: String,
        currentUserID: String,
        isTargetStored: Bool,
        isLocked: Bool,
        targetAsksPin: Bool,
        canAsk: Bool
    ) {
        self.deviceID = deviceID
        self.currentUserID = currentUserID
        self.isTargetStored = isTargetStored
        self.isLocked = isLocked
        self.targetAsksPin = targetAsksPin
        self.canAsk = canAsk
    }
}

/// What the TV does with a confirmed request.
public enum TVSwitchStart: Equatable, Sendable {

    /// Not confirmed: nothing, and nothing reported.
    case ignore
    /// Already on the profile: report `Switched`.
    case alreadyThere
    /// Report `Declined`.
    case decline
    /// No PIN: switch, then report `Switched`.
    case switchNow
    /// Report `WaitingForPin`, then the TV's own prompts.
    case askPin
}

/// How the TV's own prompts ended.
public enum TVSwitchOutcome: Equatable, Sendable {

    /// The right PIN: the TV switches.
    case switched
    /// Cancel on the TV.
    case cancelledOnTV
    /// A wrong PIN, a wrong-PIN wait or a PIN the server couldn't check: nothing is reported, and the phone may still
    /// send the household PIN (`TVSwitchRules.asksAgain` says whether the TV asks again too).
    case pinFailed
    /// The sign-in failed after the checks.
    case couldNotSwitch
}

/// Why the TV's own PIN check failed, read from its message (`TVSwitchRules.pinFailure`).
public enum TVSwitchPinFailure: Equatable, Sendable {

    /// A wrong or invalid PIN that started no wait.
    case wrongPin
    /// The server couldn't check the PIN ("Try again.").
    case unchecked
    /// A wrong-PIN wait on this TV, Homestead's own limit, or anything else: no prompt again.
    case other
}

/// The TV's rules (spec §2; plan rulings T1–T5; controller ruling C9).
public enum TVSwitchRules {

    public static func start(_ status: TVSwitchStatus?, on tv: TVSwitchContext) -> TVSwitchStart {
        guard let status, status.state == .sent, let target = status.targetProfileID, !target.isEmpty else { return .ignore }

        // Homestead already answers only the request's TV; a different device here is never acted on.
        if let deviceID = status.deviceID, deviceID != tv.deviceID {
            return .ignore
        }
        if CompanionHouseholdRules.normalised(target) == CompanionHouseholdRules.normalised(tv.currentUserID) {
            return .alreadyThere
        }
        guard tv.isTargetStored else { return .decline }
        guard tv.isLocked || tv.targetAsksPin else { return .switchNow }

        return tv.canAsk ? .askPin : .decline
    }

    /// `nil`: report nothing, so the request stays open for the phone's PIN (plan ruling T5).
    public static func report(after outcome: TVSwitchOutcome) -> TVSwitchState? {
        switch outcome {
        case .switched:
            .switched
        case .cancelledOnTV, .couldNotSwitch:
            .declined
        case .pinFailed:
            nil
        }
    }

    /// `message` is the TV's failed check's; `wrongPinMessages` the app's own words for a wrong or invalid PIN for the
    /// target. A miss that starts a wait says so instead, and reads as `.other`.
    public static func pinFailure(message: String, wrongPinMessages: [String]) -> TVSwitchPinFailure {
        if wrongPinMessages.contains(message) {
            return .wrongPin
        }
        if message == HouseholdCopy.serverPinUnchecked {
            return .unchecked
        }
        return .other
    }

    /// After a failed PIN on the TV (controller ruling C9, as Who's Watching): the usual message, then the prompt again
    /// while Homestead still waits for a PIN (`state`, read afresh) and no wrong-PIN wait runs on this TV. Otherwise only
    /// the phone can finish. Nothing new is reported either way.
    public static func asksAgain(after failure: TVSwitchPinFailure, state: TVSwitchState?, isWaitRunning: Bool) -> Bool {
        failure != .other && state == .waitingForPin && !isWaitRunning
    }
}
