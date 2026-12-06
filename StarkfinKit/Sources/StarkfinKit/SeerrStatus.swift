//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// Seerr `MediaRequestStatus` (`request.status`).
public enum SeerrRequestStatus: Int, Sendable {
    case pending = 1
    case approved = 2
    case declined = 3
    case failed = 4
    case completed = 5
}

/// Seerr `MediaStatus` (`media.status`, `mediaInfo.status`, per-season status).
public enum SeerrMediaStatus: Int, Sendable {
    case unknown = 1
    case pending = 2
    case processing = 3
    case partiallyAvailable = 4
    case available = 5
    case blocklisted = 6
    case deleted = 7
}

/// The status badge users see (spec 5.7).
public enum SeerrBadge: Equatable, Sendable, CaseIterable {

    public enum Tone: Equatable, Sendable {
        /// Surface fill: waiting on someone.
        case neutral
        /// Accent fill: on its way.
        case accent
        /// Success green: watchable now.
        case success
    }

    case pendingApproval
    case requested
    case approved
    case declined
    case failed
    case processing
    case partiallyAvailable
    case available
    /// A completed request whose title Seerr has since marked deleted: it can be requested again.
    case removed

    public var title: String {
        switch self {
        case .pendingApproval: "Pending approval"
        case .requested: "Requested"
        case .approved: "Approved"
        case .declined: "Declined"
        case .failed: "Failed"
        case .processing: "Processing"
        case .partiallyAvailable: "Partially available"
        case .available: "Available"
        case .removed: "Removed"
        }
    }

    public var systemImage: String {
        switch self {
        case .pendingApproval: "clock"
        case .requested: "paperplane"
        case .approved: "checkmark"
        case .declined: "xmark"
        case .failed: "exclamationmark.triangle"
        case .processing: "arrow.down.circle"
        case .partiallyAvailable: "circle.lefthalf.filled"
        case .available: "checkmark.circle.fill"
        case .removed: "minus.circle"
        }
    }

    public var tone: Tone {
        switch self {
        case .pendingApproval, .requested, .declined, .failed, .removed: .neutral
        case .approved, .processing: .accent
        case .partiallyAvailable, .available: .success
        }
    }

    /// Available titles open their Jellyfin page from the Requests page.
    public var isInLibrary: Bool {
        self == .available || self == .partiallyAvailable
    }
}

public enum SeerrStatusMapping {

    /// The badge for one of the user's requests (Requests page, and the reply to `POST request`).
    /// The request's own state wins while it waits or was declined; after that the title's state.
    /// A failed request says so unless the title arrived anyway. A completed request whose title was
    /// since deleted says "Removed" (NER-868 L9).
    public static func badge(requestStatus: Int, mediaStatus: Int?) -> SeerrBadge {
        switch SeerrRequestStatus(rawValue: requestStatus) {
        case .declined:
            return .declined
        case .pending:
            return .pendingApproval
        default:
            break
        }

        let failed = SeerrRequestStatus(rawValue: requestStatus) == .failed

        switch mediaStatus.flatMap(SeerrMediaStatus.init(rawValue:)) {
        case .available:
            return .available
        case .partiallyAvailable:
            return .partiallyAvailable
        case .processing where !failed:
            return .processing
        default:
            if failed {
                return .failed
            }
            guard SeerrRequestStatus(rawValue: requestStatus) == .completed else { return .approved }

            return mediaStatus == SeerrMediaStatus.deleted.rawValue ? .removed : .available
        }
    }

    /// The label on a "Not in your library" search result. `nil` when nobody has asked for it yet.
    public static func searchBadge(mediaStatus: Int?) -> SeerrBadge? {
        switch mediaStatus.flatMap(SeerrMediaStatus.init(rawValue:)) {
        case .pending: .requested
        case .processing: .processing
        case .partiallyAvailable: .partiallyAvailable
        case .available: .available
        default: nil
        }
    }

    /// The title's state on the request detail page. A pending title shows "Pending approval".
    /// A pending or processing title whose open requests (all but declined) all failed shows
    /// "Failed": Seerr leaves the media at Processing after a failed send.
    public static func titleBadge(mediaStatus: Int?, requests: [SeerrMediaRequest]? = nil) -> SeerrBadge? {
        let status = mediaStatus.flatMap(SeerrMediaStatus.init(rawValue:))

        switch status {
        case .pending, .processing:
            let open = (requests ?? []).filter { $0.status != SeerrRequestStatus.declined.rawValue }
            if !open.isEmpty, open.allSatisfy({ $0.status == SeerrRequestStatus.failed.rawValue }) {
                return .failed
            }
            return status == .pending ? .pendingApproval : .processing

        case .partiallyAvailable:
            return .partiallyAvailable

        case .available:
            return .available

        default:
            return nil
        }
    }
}
