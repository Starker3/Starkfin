//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A refused Play's way out (NER-1026, spec §1): the sheet that replaces "Living room's profile can't play that", with the
/// refused Play kept to send again once the TV is on the phone's profile.
public struct CompanionSwitchOffer: Equatable, Sendable, Identifiable {

    public var deviceID: String
    /// The TV's session the Play was refused for; the switch request goes to it.
    public var sessionID: String
    /// The profile signed in on the TV.
    public var tvUserID: String
    /// The refused Play: the same item, start, version and tracks go again after the switch.
    public var request: CompanionPlayRequest
    /// "Non Sequitur", or the show for an episode (`CompanionSwitchRules.titleName`).
    public var titleName: String
    /// "Apple TV · Kids" (NER-1001's title).
    public var tvTitle: String
    /// "Apple TV".
    public var tvKind: String
    /// "Kids", when the phone knows it.
    public var tvProfileName: String?
    /// The phone's own profile, the household's main account: "main".
    public var phoneProfileName: String
    /// "iPhone" or "iPad".
    public var device: String

    public init(
        deviceID: String,
        sessionID: String,
        tvUserID: String,
        request: CompanionPlayRequest,
        titleName: String,
        tvTitle: String,
        tvKind: String,
        tvProfileName: String?,
        phoneProfileName: String,
        device: String
    ) {
        self.deviceID = deviceID
        self.sessionID = sessionID
        self.tvUserID = tvUserID
        self.request = request
        self.titleName = titleName
        self.tvTitle = tvTitle
        self.tvKind = tvKind
        self.tvProfileName = tvProfileName
        self.phoneProfileName = phoneProfileName
        self.device = device
    }

    public var id: String {
        deviceID + "|" + request.itemIDs.joined(separator: ",")
    }

    // MARK: Words (spec §1)

    /// "Non Sequitur can't play on Apple TV · Kids"
    public var title: String {
        "\(titleName) can't play on \(tvTitle)"
    }

    /// "Kids's age limit or libraries don't include it." Without the profile's name, the TV's (plan ruling I3).
    public var message: String {
        "\(tvProfileName ?? tvKind)'s age limit or libraries don't include it."
    }

    /// "Switch Apple TV to main"
    public var switchTVButton: String {
        "Switch \(tvKind) to \(phoneProfileName)"
    }

    /// "Switch this phone to Kids" ("this iPad" on an iPad); `nil` without the profile's name (plan ruling I3).
    public var switchPhoneButton: String? {
        tvProfileName.map { "Switch this \(device == "iPad" ? "iPad" : "phone") to \($0)" }
    }

    /// "Switching Apple TV…"
    public var switching: String {
        "Switching \(tvKind)…"
    }

    /// "Apple TV needs the household PIN to switch to main."
    public var pinNeeded: String {
        "\(tvKind) needs the household PIN to switch to \(phoneProfileName)."
    }

    /// "Apple TV didn't get that. Enter the PIN on the TV." (`503`: the approval is kept.)
    public var tvDidntGet: String {
        "\(tvKind) didn't get that. Enter the PIN on the TV."
    }

    /// "If Apple TV still asks, enter the PIN on the TV." Under "Switching Apple TV…" when the phone's PIN may not have
    /// reached the TV (`CompanionSwitchFlow.hintsPinOnTV`).
    public var pinOnTVHint: String {
        "If \(tvKind) still asks, enter the PIN on the TV."
    }

    /// "Apple TV didn't switch. Try on the TV."
    public var failed: String {
        "\(tvKind) didn't switch. Try on the TV."
    }
}

/// One read of the request while the phone waits.
public enum CompanionSwitchAnswer: Equatable, Sendable {

    /// Homestead's `GET remote/switch/{id}`.
    case state(TVSwitchState)
    /// `404`: Homestead forgot it (expired, or a restart).
    case gone
    /// No answer, or another failure: changes nothing.
    case failed
    /// The TV list shows the TV on the phone's profile.
    case tvOnPhoneProfile
}

/// Homestead's answer to the household PIN typed on the phone (`POST remote/switch/{id}/pin`).
public enum CompanionSwitchPinResult: Equatable, Sendable {
    case accepted
    case wrong
    case tooMany
    /// `404`/`409`: no longer waiting for a PIN, or (`409`) no household PIN on Homestead to check it against: "Enter
    /// the PIN on the TV." until the next read says why.
    case notWaiting
    case unchecked
    /// `503`: Jellyfin couldn't deliver the approval to the TV; it is kept, and the TV can still switch by its own prompt.
    case tvDidntGet
}

/// "Switch Apple TV to main", from the request to the end (spec §1; plan rulings I4 and I5).
public struct CompanionSwitchFlow: Equatable, Sendable {

    public enum Phase: Equatable, Sendable {
        /// "Switching Apple TV…", before the TV's first answer.
        case sending
        /// The TV asks for the household PIN: the phone's PIN field.
        case waitingForPin
        /// The PIN was taken; the TV is switching.
        case switching
        case switched
        case failed
    }

    /// The spec's 15 s for the TV's first answer (an older TV app never answers).
    public static let firstAnswerSeconds: TimeInterval = 15
    /// A request's lifetime on Homestead: the longest the phone waits for a PIN and the switch.
    public static let lifetimeSeconds: TimeInterval = 60

    /// Homestead accepts a TV's `Switched` just after the minute when it was waiting for a PIN or approved, so an
    /// `Expired` read is watched this long for it (controller rulings C1 and C4).
    public static let expiredGraceSeconds: TimeInterval = 5

    public let startedAt: Date
    /// When the request was first read as `Expired`.
    private var expiredAt: Date?
    public private(set) var phase: Phase = .sending
    /// Homestead's id for the request, once it took it.
    public private(set) var requestID: String?
    /// A wrong PIN's or another refusal's words under the PIN field.
    public private(set) var pinMessage: String?
    /// The phone's PIN may not have reached the TV (a `503`, or a request no longer waiting for it): while switching,
    /// the sheet says the PIN can also be typed on the TV (`CompanionSwitchOffer.pinOnTVHint`).
    public private(set) var hintsPinOnTV = false

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }

    public var isFinished: Bool {
        phase == .switched || phase == .failed
    }

    public mutating func requestAccepted(requestID: String) {
        guard phase == .sending, self.requestID == nil else { return }

        self.requestID = requestID
    }

    /// Homestead refused the request, or didn't answer it.
    public mutating func requestRefused() {
        guard !isFinished else { return }

        phase = .failed
    }

    public mutating func read(_ answer: CompanionSwitchAnswer, now: Date) {
        guard !isFinished else { return }

        switch answer {
        case .tvOnPhoneProfile, .state(.switched):
            phase = .switched
            pinMessage = nil
            return

        case .state(.declined), .gone:
            phase = .failed
            return

        case .state(.expired):
            if expiredAt == nil {
                expiredAt = now
            }
            tick(now: now)
            return

        case .state(.waitingForPin):
            // A read sent before the PIN was taken doesn't ask for it again.
            if phase == .sending {
                phase = .waitingForPin
            }

        case .state(.approved):
            if phase == .sending || phase == .waitingForPin {
                phase = .switching
                pinMessage = nil
            }

        case .state(.sent), .failed:
            break
        }

        tick(now: now)
    }

    /// The limits: 15 s for the first answer, then the request's minute.
    public mutating func tick(now: Date) {
        // Past the minute, while waiting for a PIN or an approval: the same 5 s an `Expired` read starts.
        if expiredAt == nil, phase == .waitingForPin || phase == .switching,
           now.timeIntervalSince(startedAt) >= Self.lifetimeSeconds
        {
            expiredAt = now
        }

        if let expiredAt, !isFinished {
            if now.timeIntervalSince(expiredAt) >= Self.expiredGraceSeconds {
                phase = .failed
            }
            return
        }

        let elapsed = now.timeIntervalSince(startedAt)

        switch phase {
        case .sending:
            if elapsed >= Self.firstAnswerSeconds {
                phase = .failed
            }

        case .waitingForPin, .switching:
            break

        case .switched, .failed:
            break
        }
    }

    /// `mainName` is the household's main account, whose household PIN this is (the phone's own profile).
    /// `tvKind` is the offer's: "Apple TV".
    public mutating func pinAnswered(_ result: CompanionSwitchPinResult, mainName: String, tvKind: String) {
        guard phase == .waitingForPin else { return }

        switch result {
        case .accepted:
            phase = .switching
            pinMessage = nil
            hintsPinOnTV = false

        case .wrong:
            pinMessage = HouseholdCopy.wrongMainPin(main: mainName)

        case .tooMany:
            // A `429` can be the household remote's shared command limit as well as Homestead's wrong-PIN limit.
            pinMessage = CompanionCopy.switchTooManyTries

        case .unchecked:
            pinMessage = HouseholdCopy.serverPinUnchecked

        case .tvDidntGet:
            pinMessage = "\(tvKind) didn't get that. Enter the PIN on the TV."
            hintsPinOnTV = true

        case .notWaiting:
            // Also Homestead with no household PIN to check (`409`). A later read moves on if the TV did.
            pinMessage = CompanionCopy.switchEnterPinOnTV
            hintsPinOnTV = true
        }
    }
}

/// The phone's rules for the switch (spec §1; plan rulings I1–I5).
public enum CompanionSwitchRules {

    /// `X-Homestead-Refusal` when the TV's profile can't see the title (step B's ruling B6).
    public static let profileLimitsRefusal = "profile-limits"

    /// The sheet for a refused Play, or `nil` to keep step B's toast: only a `profile-limits` refusal from another
    /// household profile's TV (Homestead's route) whose profile is known (plan ruling I1).
    public static func offer(
        refusal: String?,
        route: CompanionRoute,
        session: CompanionSession,
        request: CompanionPlayRequest,
        titleName: String,
        tvTitle: String,
        tvKind: String,
        tvProfileName: String?,
        phoneProfileName: String,
        device: String
    ) -> CompanionSwitchOffer? {
        guard refusal == profileLimitsRefusal,
              route == .homestead,
              let tvUserID = session.userID, !tvUserID.isEmpty,
              !phoneProfileName.isEmpty
        else { return nil }

        return CompanionSwitchOffer(
            deviceID: session.deviceID,
            sessionID: session.id,
            tvUserID: tvUserID,
            request: request,
            titleName: titleName,
            tvTitle: tvTitle,
            tvKind: tvKind,
            tvProfileName: tvProfileName.flatMap { $0.isEmpty ? nil : $0 },
            phoneProfileName: phoneProfileName,
            device: device
        )
    }

    /// An episode is named by its show; anything else by its name; "This title" with neither (plan ruling I2).
    public static func titleName(isEpisode: Bool, name: String?, seriesName: String?) -> String {
        let candidates = isEpisode ? [seriesName, name] : [name]

        for candidate in candidates {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }
        return "This title"
    }

    /// `status`: the HTTP status of `POST remote/switch/{id}/pin`, `nil` for no answer.
    public static func pinResult(status: Int?) -> CompanionSwitchPinResult {
        switch status {
        case let status? where (200 ..< 300).contains(status):
            .accepted
        case 400:
            .wrong
        case 429:
            .tooMany
        case 404, 409:
            .notWaiting
        case 503:
            .tvDidntGet
        default:
            .unchecked
        }
    }
}

public extension CompanionCopy {

    /// Opens the PIN pad again after Cancel (plan ruling I5).
    static let enterHouseholdPin = "Enter household PIN"

    /// A `429` to the phone's PIN: wrong PINs or the household remote's command limit, so it names neither.
    static let switchTooManyTries = "Too many tries. Try again shortly."

    /// The phone's PIN wasn't taken (`404`/`409`): the TV's own prompt can still take it.
    static let switchEnterPinOnTV = "Enter the PIN on the TV."
}
