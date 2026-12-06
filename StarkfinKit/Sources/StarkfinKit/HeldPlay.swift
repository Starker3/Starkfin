//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

// The phone's PIN for a play held on Who's Watching (NER-1035, spec §1; Homestead 1.0.5). When a phone's Play reaches a
// TV on Who's Watching and the profile needs a PIN (NER-1032), the TV opens a held-play request with Homestead naming the
// kind of PIN (`POST remote/held-play`), then shows its own prompt as before. The phone reads the TV session's request
// after its Play (`GET remote/sessions/{id}/held-play`) and offers the PIN too. The rest is NER-1026's switch protocol:
// the phone's PIN (`POST remote/switch/{id}/pin`), Homestead's approval to the TV, the TV's redeem and its reports.

/// Which PIN a held play needs (spec §1, owner decision P2): the phone takes only PINs the server can check.
public enum HeldPlayPinKind: String, Equatable, Sendable, CaseIterable {

    /// The main's PIN, when "Ask for household PIN to open this account" is on.
    case household = "Household"
    /// A household profile's own PIN on the server.
    case profile = "Profile"
    /// A PIN on this TV only, or a profile lock: typed on the TV.
    case tvOnly = "TVOnly"

    /// Homestead's name for the kind, in any case; `nil` for a name this app doesn't know.
    public init?(homestead text: String) {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let kind = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(wanted) == .orderedSame }) else {
            return nil
        }

        self = kind
    }
}

/// `POST remote/held-play`: the TV's request, for its own signed-in profile. Answered `201` with a `TVSwitchTicket`.
public struct HeldPlayRequestBody: Encodable, Equatable, Sendable {

    public var pinKind: String

    public init(pinKind: HeldPlayPinKind) {
        self.pinKind = pinKind.rawValue
    }

    private enum CodingKeys: String, CodingKey {
        case pinKind = "PinKind"
    }
}

/// `GET remote/sessions/{id}/held-play` (only while it waits for a PIN; otherwise `404`), and `GET remote/switch/{id}`
/// for a held play (Homestead 1.0.5 answers it with this view, not the switch's).
public struct HeldPlayStatus: Decodable, Equatable, Sendable {

    public var requestID: String
    /// `nil` when Homestead names a state this app doesn't know.
    public var state: TVSwitchState?
    public var profileID: String?
    public var profileName: String?
    /// `nil` when Homestead names a kind this app doesn't know: the phone treats it as typed on the TV.
    public var pinKind: HeldPlayPinKind?
    public var expiresAt: String?

    public init(
        requestID: String,
        state: TVSwitchState?,
        profileID: String? = nil,
        profileName: String? = nil,
        pinKind: HeldPlayPinKind?,
        expiresAt: String? = nil
    ) {
        self.requestID = requestID
        self.state = state
        self.profileID = profileID
        self.profileName = profileName
        self.pinKind = pinKind
        self.expiresAt = expiresAt
    }

    /// Read with `HomesteadJSON`, which lowers the first letter of each key.
    private enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
        case state
        case profileID = "profileId"
        case profileName
        case pinKind
        case expiresAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.requestID = try container.decode(String.self, forKey: .requestID)
        self.state = try container.decodeIfPresent(String.self, forKey: .state).flatMap(TVSwitchState.init(homestead:))
        self.profileID = try container.decodeIfPresent(String.self, forKey: .profileID)
        self.profileName = try container.decodeIfPresent(String.self, forKey: .profileName)
        self.pinKind = try container.decodeIfPresent(String.self, forKey: .pinKind).flatMap(HeldPlayPinKind.init(homestead:))
        self.expiresAt = try container.decodeIfPresent(String.self, forKey: .expiresAt)
    }
}

/// Homestead 1.0.5's held-play routes; the rest are the switch's (`TVSwitchAPI`).
public enum HeldPlayAPI {

    public static let openPath = TVSwitchAPI.remotePath + "held-play"

    private static let pathCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))

    public static func sessionPath(sessionID: String) -> String {
        let id = sessionID.addingPercentEncoding(withAllowedCharacters: pathCharacters) ?? sessionID
        return TVSwitchAPI.remotePath + "sessions/" + id + "/held-play"
    }
}

// MARK: - The TV

/// The Apple TV's rules for a held play's request (spec §1, "What the TVs do").
public enum HeldPlayTVRules {

    /// `isLocked`: a profile lock is in force (its unlock prompt comes first, on the TV). `ownPin`: a household
    /// profile's own PIN as its main's list says (`nil` for any other account). `isServerMain`: a household main whose
    /// open check asks for its household PIN on the server.
    public static func pinKind(isLocked: Bool, ownPin: HouseholdOwnPin?, isServerMain: Bool) -> HeldPlayPinKind {
        guard !isLocked else { return .tvOnly }

        if let ownPin {
            if case .server = ownPin {
                return .profile
            }
            return .tvOnly
        }
        return isServerMain ? .household : .tvOnly
    }

    /// `Switched` when the profile opened (whichever side's PIN), `Declined` when the prompt was cancelled or the checks
    /// ended without the right PIN.
    public static func report(opened: Bool) -> TVSwitchState {
        opened ? .switched : .declined
    }

    /// The TV skips its prompt only after Homestead's `204` to the redeem.
    public static func redeemed(status: Int?) -> Bool {
        status == 204
    }

    /// Whether a failed redeem is tried once more after a second: a server error or a timeout (as NER-1026's fix round 1).
    public static func retriesRedeem(status: Int?, isTimeout: Bool) -> Bool {
        if let status {
            return (500 ... 599).contains(status)
        }
        return isTimeout
    }

    // MARK: An approval's route (controller ruling b)

    /// `openedID`: the held play's request id once H1 answered. `isOpening`: H1 hasn't answered yet. `isAsking`: the
    /// TV's prompt for the held play is up (or about to ask again).
    public static func route(approvalID: String, openedID: String?, isOpening: Bool, isAsking: Bool) -> HeldPlayApprovalRoute {
        guard isAsking else { return .switchCoordinator }

        if let openedID {
            return openedID == approvalID ? .heldPlay : .switchCoordinator
        }
        // Homestead made the request before its answer reached the TV, and the phone was quicker.
        return isOpening ? .holdUntilOpened : .switchCoordinator
    }

    /// Once H1 answered (`openedID`, `nil` when it failed or timed out), what happens to an approval held meanwhile.
    public static func afterOpened(heldApprovalID: String?, openedID: String?, isStillAsking: Bool) -> HeldPlayOpenedApproval {
        guard let heldApprovalID else { return .none }
        guard heldApprovalID == openedID else { return .passOn(heldApprovalID) }

        return isStillAsking ? .approve(heldApprovalID) : .drop
    }

    // MARK: Back during the redeem (controller ruling c)

    /// The TV's prompt was cancelled, or its checks gave up. While the phone's approval is being redeemed, the TV waits
    /// for the redeem (P1: the phone's right PIN came first).
    public static func tvEnded(isRedeeming: Bool) -> HeldPlayTVEnd {
        isRedeeming ? .waitForRedeem : .endNow
    }

    /// The redeem answered. `isStillRequest`: the held play is still this request's (not played on the TV's own PIN, not
    /// ended, not replaced). `isAsking`: the TV's prompt is still up. `isWaitingOnRedeem`: the prompt ended during the
    /// redeem and waits for it (`tvEnded`).
    public static func afterRedeem(status: Int?, isStillRequest: Bool, isAsking: Bool, isWaitingOnRedeem: Bool) -> HeldPlayRedeemOutcome {
        guard isStillRequest, isAsking || isWaitingOnRedeem else { return .ignore }

        if redeemed(status: status) {
            return .play
        }
        return isWaitingOnRedeem ? .cancelStands : .keepAsking
    }
}

/// Where the TV sends a `starkfin:switch-approved:v1:<id>`.
public enum HeldPlayApprovalRoute: Equatable, Sendable {

    /// The held play's own request: redeem it.
    case heldPlay
    /// H1 hasn't answered, so the id isn't known yet: keep it until it does.
    case holdUntilOpened
    /// Anything else: NER-1026's switch coordinator.
    case switchCoordinator
}

/// An approval held while H1 was pending, once H1 answered.
public enum HeldPlayOpenedApproval: Equatable, Sendable {

    case none
    /// The held play's request: redeem it now.
    case approve(String)
    /// Another request, or H1 failed: the switch coordinator's.
    case passOn(String)
    /// The held play's, but its checks have ended: nothing.
    case drop
}

/// What the TV does when its prompt was cancelled or its checks gave up.
public enum HeldPlayTVEnd: Equatable, Sendable {

    /// Nothing plays; report `Declined`.
    case endNow
    /// The phone's approval is being redeemed: its answer decides.
    case waitForRedeem
}

/// What the TV does once the redeem answered.
public enum HeldPlayRedeemOutcome: Equatable, Sendable {

    /// A `204`: close any prompt, open the profile, play, report `Switched`.
    case play
    /// Refused while the TV's prompt is still up: the prompt carries on.
    case keepAsking
    /// Refused after Back on the TV: the Cancel stands, and the TV reports `Declined`.
    case cancelStands
    /// The held play has moved on (played on the TV's PIN, ended or replaced).
    case ignore
}

// MARK: - The phone: finding the request

/// One read of `GET remote/sessions/{id}/held-play`.
public enum HeldPlayReadAnswer: Equatable, Sendable {

    case request(HeldPlayStatus)
    /// `404`: no request (yet), or a Homestead before 1.0.5.
    case none
    /// `400`, `401` or `403`: this phone can't read it, so it stops looking.
    case refused
    /// No answer, or another failure: changes nothing.
    case failed
}

/// What the phone does after a read.
public enum HeldPlayWatchStep: Equatable, Sendable {

    case keepReading
    case show(HeldPlayStatus)
    case stop
}

/// After any Play to a TV, the phone reads the TV session's held play about once a second for up to 6 s; a request
/// waiting for a PIN opens the sheet (spec §1, "The phone").
public struct HeldPlayWatch: Equatable, Sendable {

    public static let windowSeconds: TimeInterval = 6
    public static let readSeconds: TimeInterval = 1

    public let startedAt: Date
    private var isDone = false

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }

    /// `now` is when the read was sent: only a read sent inside the window counts.
    public mutating func read(_ answer: HeldPlayReadAnswer, now: Date) -> HeldPlayWatchStep {
        guard !isDone else { return .stop }

        // The window applies to when each read was sent, so a slow read never stretches it.
        guard now.timeIntervalSince(startedAt) < Self.windowSeconds else {
            isDone = true
            return .stop
        }

        switch answer {
        case let .request(status):
            if status.state == .waitingForPin, TVSwitchMessage.isValidRequestID(status.requestID) {
                isDone = true
                return .show(status)
            }

        case .refused:
            isDone = true
            return .stop

        case .none, .failed:
            break
        }

        return .keepReading
    }

    /// `status`: the read's HTTP status, `nil` for no answer.
    public static func answer(status: Int?) -> HeldPlayReadAnswer {
        switch status {
        case 404:
            .none
        case 400, 401, 403:
            .refused
        default:
            .failed
        }
    }
}

// MARK: - The phone: the sheet

/// The sheet for a held play (spec §1): "Apple TV · Kids is waiting for a PIN".
public struct HeldPlayPrompt: Equatable, Sendable, Identifiable {

    public var requestID: String
    /// The TV's session the Play went to.
    public var sessionID: String
    public var deviceID: String
    public var pinKind: HeldPlayPinKind
    /// "Bluey", or the show for an episode (`CompanionSwitchRules.titleName`).
    public var titleName: String
    /// "Apple TV · Kids" (NER-1001's title).
    public var tvTitle: String
    /// "Apple TV".
    public var tvKind: String
    /// "Kids", when known.
    public var profileName: String?
    /// The household's main account, whose household PIN this is, when known.
    public var mainName: String?
    /// Homestead's `ExpiresAt`, as written (`HeldPlayFlow.requestStart`).
    public var expiresAt: String?

    public init(
        requestID: String,
        sessionID: String,
        deviceID: String,
        pinKind: HeldPlayPinKind,
        titleName: String,
        tvTitle: String,
        tvKind: String,
        profileName: String?,
        mainName: String?,
        expiresAt: String? = nil
    ) {
        self.requestID = requestID
        self.sessionID = sessionID
        self.deviceID = deviceID
        self.pinKind = pinKind
        self.titleName = titleName
        self.tvTitle = tvTitle
        self.tvKind = tvKind
        self.profileName = Self.nonEmpty(profileName)
        self.mainName = Self.nonEmpty(mainName)
        self.expiresAt = expiresAt
    }

    /// From a session's request: an unknown kind is typed on the TV; Homestead's profile name first, else the phone's.
    public init(
        _ status: HeldPlayStatus,
        sessionID: String,
        deviceID: String,
        titleName: String,
        tvTitle: String,
        tvKind: String,
        knownProfileName: String?,
        mainName: String?
    ) {
        self.init(
            requestID: status.requestID,
            sessionID: sessionID,
            deviceID: deviceID,
            pinKind: status.pinKind ?? .tvOnly,
            titleName: titleName,
            tvTitle: tvTitle,
            tvKind: tvKind,
            profileName: Self.nonEmpty(status.profileName) ?? knownProfileName,
            mainName: mainName,
            expiresAt: status.expiresAt
        )
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }

        return text
    }

    public var id: String {
        requestID
    }

    /// Whether the phone offers a PIN field (P2): the household PIN and a profile's own PIN only.
    public var takesPin: Bool {
        pinKind != .tvOnly
    }

    // MARK: Words (spec §1)

    /// "Apple TV · Kids is waiting for a PIN"
    public var title: String {
        "\(tvTitle) is waiting for a PIN"
    }

    /// The second line before the title's name, which the sheet shows in italics: "Type Kids's PIN to play ". The
    /// whole line for a TV-only PIN.
    public var messageLead: String {
        switch pinKind {
        case .household:
            "Type the household PIN to play "
        case .profile:
            "Type \(profileName.map { "\($0)'s" } ?? "the profile's") PIN to play "
        case .tvOnly:
            "Type the PIN on the TV."
        }
    }

    /// After the title's name: " there, or type it on the TV." Empty for a TV-only PIN.
    public var messageTail: String {
        takesPin ? " there, or type it on the TV." : ""
    }

    /// "Type Kids's PIN to play Bluey there, or type it on the TV."
    public var message: String {
        takesPin ? messageLead + titleName + messageTail : messageLead
    }

    /// The button that opens the PIN pad again after its Cancel.
    public var pinButton: String {
        pinKind == .household ? CompanionCopy.enterHouseholdPin : "Enter PIN"
    }

    /// Homestead's usual wrong-PIN words: the household PIN's names the main; a profile's is the app's own wording for
    /// that profile (`profileWording`).
    public func wrongPin(profileWording: String) -> String {
        switch pinKind {
        case .household:
            mainName.map(HouseholdCopy.wrongMainPin(main:)) ?? "That isn't the household PIN."
        case .profile, .tvOnly:
            profileWording
        }
    }
}

// MARK: - The phone: following the request

/// One read of `GET remote/switch/{id}` while the sheet shows.
public enum HeldPlayAnswer: Equatable, Sendable {

    case state(TVSwitchState)
    /// `404`: Homestead forgot it (expired, or a restart).
    case gone
    /// No answer, or another failure: changes nothing.
    case failed
}

/// The sheet from the request to the end: the TV plays (`Switched`), or the request ends (`Declined`, expiry).
public struct HeldPlayFlow: Equatable, Sendable {

    public enum Phase: Equatable, Sendable {
        /// The PIN field (or the TV-only line).
        case waitingForPin
        /// A PIN was taken (this phone's or another's): the TV is opening the profile.
        case approved
        /// The TV opened the profile and plays.
        case switched
        /// Cancelled on the TV, expired, or forgotten: nothing plays.
        case ended
    }

    /// A request's lifetime on Homestead.
    public static let lifetimeSeconds: TimeInterval = 60
    /// Homestead takes a TV's `Switched` just after the minute, so an `Expired` read is watched this long for it
    /// (as the switch's, controller rulings C1 and C4).
    public static let expiredGraceSeconds: TimeInterval = 5

    /// When Homestead opened the request (`requestStart`), or when the sheet opened.
    public let startedAt: Date
    /// When a read first said `Expired`.
    private var expiredAt: Date?
    /// The last read that found the request still going: past the minute by this phone's clock, the server's decides.
    private var liveAt: Date?
    public private(set) var phase: Phase = .waitingForPin
    /// A wrong PIN's or another refusal's words under the field.
    public private(set) var pinMessage: String?
    /// This phone's PIN was taken.
    public private(set) var pinTakenHere = false

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }

    /// When Homestead opened the request: its `ExpiresAt` less the minute, never later than `now` (a server clock ahead
    /// of the phone's never lengthens it). `now` when it's missing or unreadable.
    public static func requestStart(expiresAt: String?, now: Date) -> Date {
        guard let expiresAt, let expiry = parseExpiry(expiresAt) else { return now }

        return min(now, expiry.addingTimeInterval(-lifetimeSeconds))
    }

    /// ISO 8601 as .NET writes it: any fractional digits (dropped), `Z`, an offset, or no zone (read as UTC).
    static func parseExpiry(_ text: String) -> Date? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if let fraction = text.range(of: #"\.\d+"#, options: .regularExpression) {
            text.removeSubrange(fraction)
        }
        if text.range(of: #"(Z|[+-]\d{2}:?\d{2})$"#, options: .regularExpression) == nil {
            text += "Z"
        }

        return ISO8601DateFormatter().date(from: text)
    }

    public var isFinished: Bool {
        phase == .switched || phase == .ended
    }

    public mutating func read(_ answer: HeldPlayAnswer, now: Date) {
        guard !isFinished else { return }

        switch answer {
        case .state(.switched):
            phase = .switched
            pinMessage = nil
            return

        case .state(.declined), .gone:
            phase = .ended
            return

        case .state(.expired):
            if expiredAt == nil {
                expiredAt = now
            }

        case .state(.approved):
            liveAt = now
            if phase == .waitingForPin {
                phase = .approved
                pinMessage = nil
            }

        case .state(.waitingForPin), .state(.sent):
            liveAt = now

        case .failed:
            break
        }

        tick(now: now)
    }

    /// An `Expired` read, then 5 s for a late `Switched`. With no answer, the request's minute and the same 5 s, unless
    /// a read in the last 5 s found it still going.
    public mutating func tick(now: Date) {
        guard !isFinished else { return }

        if let expiredAt {
            if now.timeIntervalSince(expiredAt) >= Self.expiredGraceSeconds {
                phase = .ended
            }
            return
        }

        let isPastMinute = now.timeIntervalSince(startedAt) >= Self.lifetimeSeconds + Self.expiredGraceSeconds
        let isRecentlyLive = liveAt.map { now.timeIntervalSince($0) < Self.expiredGraceSeconds } ?? false
        if isPastMinute, !isRecentlyLive {
            phase = .ended
        }
    }

    /// `wrongPin`: `HeldPlayPrompt.wrongPin`. `tvKind`: "Apple TV".
    public mutating func pinAnswered(_ result: CompanionSwitchPinResult, wrongPin: String, tvKind: String) {
        guard phase == .waitingForPin else { return }

        switch result {
        case .accepted:
            phase = .approved
            pinMessage = nil
            pinTakenHere = true

        case .wrong:
            pinMessage = wrongPin

        case .tooMany:
            pinMessage = CompanionCopy.switchTooManyTries

        case .unchecked:
            pinMessage = HouseholdCopy.serverPinUnchecked

        case .tvDidntGet:
            pinMessage = "\(tvKind) didn't get that. Enter the PIN on the TV."

        case .notWaiting:
            pinMessage = CompanionCopy.switchEnterPinOnTV
        }
    }

    /// "Playing on Apple TV" when the TV played on its own PIN (spec §1); `nil` otherwise.
    public func closingNotice(tvKind: String) -> String? {
        phase == .switched && !pinTakenHere ? CompanionCopy.playingOn(name: tvKind) : nil
    }
}
