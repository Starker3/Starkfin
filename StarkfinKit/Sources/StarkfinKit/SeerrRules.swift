//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What one availability check decided (spec 5.1, 6).
public enum SeerrCheckOutcome: Equatable, Sendable {

    /// Seerr is active and this Jellyfin user is linked.
    case on(userID: Int)
    /// A real no: inactive, unlinked, or no plugin (404). Not asked again this session.
    case off
    /// No answer: a timeout, no network, a cancelled check, a server error or an unreadable reply.
    /// Asked again on the next activation, so a check lost to Wi-Fi rejoining after wake doesn't
    /// hide Requests for the whole session.
    case pending
}

/// Whether requests are available to this user (spec 5.1, 6).
public enum SeerrAvailability {

    /// The Seerr user id when Seerr is active and this Jellyfin user is linked, else `nil`
    /// (the Requests item and the search row stay hidden).
    public static func userID(for status: SeerrUserStatus) -> Int? {
        guard status.active, status.userFound != false else { return nil }

        return status.jellyseerrUserId.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// The outcome of a status the proxy answered with.
    public static func outcome(for status: SeerrUserStatus) -> SeerrCheckOutcome {
        userID(for: status).map { .on(userID: $0) } ?? .off
    }

    /// The outcome of a check that threw. `statusCode` is the HTTP status when the server answered,
    /// `nil` for a timeout, no network or a cancelled request.
    public static func outcome(failureStatusCode statusCode: Int?) -> SeerrCheckOutcome {
        statusCode == 404 ? .off : .pending
    }
}

/// The Requests page list. The proxy ignores `requestedBy`, so the filter runs here.
public enum MyRequests {

    /// The user's own requests, newest first. Requests without a date keep their order, last.
    public static func filter(_ requests: [SeerrMediaRequest], userID: Int) -> [SeerrMediaRequest] {
        let mine = requests.enumerated().filter { $0.element.requestedBy?.id == userID }

        return mine.sorted { lhs, rhs in
            switch (lhs.element.createdAt, rhs.element.createdAt) {
            case let (left?, right?) where left != right:
                // ISO 8601 strings in one format sort by time.
                left > right
            case (.some, nil):
                true
            case (nil, .some):
                false
            default:
                lhs.offset < rhs.offset
            }
        }
        .map(\.element)
    }
}

/// The "Not in your library" search row (spec 5.7).
public enum SeerrSearchFilter {

    /// Movies and shows only (no people), without titles already available, without TMDB's adult titles,
    /// without repeats.
    public static func notInLibrary(_ results: [SeerrSearchResult]) -> [SeerrSearchResult] {
        var seen: Set<String> = []

        return results.filter { result in
            guard result.type != nil,
                  result.adult != true,
                  result.mediaInfo?.status != SeerrMediaStatus.available.rawValue
            else { return false }

            return seen.insert(result.rowID).inserted
        }
    }
}

/// What the request detail page shows: a badge, a Request button, or both.
public struct SeerrRequestOptions: Equatable, Sendable {

    public var badge: SeerrBadge?
    public var canRequest: Bool
    /// TV only: seasons nobody has requested and that aren't in the library, ascending.
    public var requestableSeasons: [Int]

    public init(badge: SeerrBadge?, canRequest: Bool, requestableSeasons: [Int] = []) {
        self.badge = badge
        self.canRequest = canRequest
        self.requestableSeasons = requestableSeasons
    }
}

/// A choice in the TV season picker.
public enum SeerrSeasonChoice: Equatable, Hashable, Sendable {
    case all
    case season(Int)

    public var title: String {
        switch self {
        case .all: "All Seasons"
        case let .season(number): "Season \(number)"
        }
    }
}

public enum SeerrRequestRules {

    /// Badge and Request button for a title's detail page. Blocklisted titles get neither.
    public static func options(mediaType: SeerrMediaType, details: SeerrMediaDetails) -> SeerrRequestOptions {
        let status = details.mediaInfo?.status
        let badge = SeerrStatusMapping.titleBadge(mediaStatus: status, requests: details.mediaInfo?.requests)

        if status == SeerrMediaStatus.blocklisted.rawValue {
            return SeerrRequestOptions(badge: nil, canRequest: false)
        }

        // Seerr rejects a duplicate while any request is neither declined nor completed, so a
        // failed request blocks (retrying needs MANAGE_REQUESTS). The badge still says Failed.
        let covering = (details.mediaInfo?.requests ?? []).first(where: isCovering)

        // With no title badge (e.g. a title that left the library), the covering request names the
        // state, so an open request always shows, beside the Request button for a show's other seasons.
        let shown = badge ?? covering.map { SeerrStatusMapping.badge(requestStatus: $0.status, mediaStatus: status) }

        switch mediaType {
        case .movie:
            return SeerrRequestOptions(badge: shown, canRequest: badge == nil && covering == nil)

        case .tv:
            let seasons = requestableSeasons(details: details)
            return SeerrRequestOptions(badge: shown, canRequest: !seasons.isEmpty, requestableSeasons: seasons)
        }
    }

    /// Shown on a show's request page when TMDB lists no regular seasons (newly announced, or specials
    /// only), so there is nothing to request (NER-868 L3).
    public static let noSeasonsNote = "No seasons to request yet."

    /// A line for a request page that would otherwise offer nothing and say nothing: a show with no
    /// regular seasons and no status. `nil` otherwise; blocklisted titles stay silent.
    public static func note(mediaType: SeerrMediaType, details: SeerrMediaDetails) -> String? {
        guard mediaType == .tv,
              details.mediaInfo?.status != SeerrMediaStatus.blocklisted.rawValue,
              !(details.seasons ?? []).contains(where: { $0.seasonNumber > 0 }),
              options(mediaType: mediaType, details: details).badge == nil
        else { return nil }

        return noSeasonsNote
    }

    /// Regular seasons (no specials) that aren't pending, processing or available, and that no
    /// covering request already names. As in Seerr (`MediaRequest`), every request but a declined
    /// or completed one covers its seasons, failed ones included.
    public static func requestableSeasons(details: SeerrMediaDetails) -> [Int] {
        let regular = Set((details.seasons ?? []).map(\.seasonNumber).filter { $0 > 0 })

        let taken = (details.mediaInfo?.seasons ?? [])
            .filter { season in
                let status = season.status.flatMap(SeerrMediaStatus.init(rawValue:))
                return [.pending, .processing, .partiallyAvailable, .available].contains(status)
            }
            .map(\.seasonNumber)

        let requested = (details.mediaInfo?.requests ?? [])
            .filter(isCovering)
            .flatMap { $0.seasons ?? [] }
            .map(\.seasonNumber)

        return regular.subtracting(taken).subtracting(requested).sorted()
    }

    /// Seerr's duplicate rule: a request blocks a new one unless it was declined or completed.
    /// Seerr compares requests of the same quality only, and this client sends non-4K requests,
    /// so 4K requests don't count.
    static func isCovering(_ request: SeerrMediaRequest) -> Bool {
        let closed = [SeerrRequestStatus.declined, .completed].map(\.rawValue)
        return request.is4k != true && !closed.contains(request.status)
    }

    /// The season picker: "All Seasons", then each requestable season.
    public static func seasonChoices(requestableSeasons: [Int]) -> [SeerrSeasonChoice] {
        guard !requestableSeasons.isEmpty else { return [] }

        return [.all] + requestableSeasons.map(SeerrSeasonChoice.season)
    }

    /// The `POST request` body. "All Seasons" sends `"all"` when every regular season is still
    /// open, otherwise exactly the open ones.
    public static func body(
        mediaType: SeerrMediaType,
        details: SeerrMediaDetails,
        choice: SeerrSeasonChoice = .all
    ) -> SeerrRequestBody {
        switch mediaType {
        case .movie:
            return SeerrRequestBody(movie: details.id)

        case .tv:
            switch choice {
            case let .season(number):
                return SeerrRequestBody(tv: details.id, seasons: .numbers([number]))

            case .all:
                let open = requestableSeasons(details: details)
                let regularCount = (details.seasons ?? []).count(where: { $0.seasonNumber > 0 })

                return SeerrRequestBody(
                    tv: details.id,
                    seasons: open.count == regularCount ? .all : .numbers(open)
                )
            }
        }
    }
}

/// Finds the Jellyfin copy of a TMDB title among `/Items` results (spec 5.7: an available title
/// opens its Jellyfin page).
public enum TMDBLibraryMatch {

    /// The index of the first item whose provider ids hold this TMDB id. Keys match case-insensitively
    /// (Jellyfin sends "Tmdb").
    public static func firstIndex(in providerIDs: [[String: String]?], tmdbID: Int) -> Int? {
        let wanted = String(tmdbID)

        return providerIDs.firstIndex { ids in
            ids?.contains { key, value in
                key.lowercased() == "tmdb" && value.trimmingCharacters(in: .whitespaces) == wanted
            } ?? false
        }
    }

    /// A library item's TMDB id, from its provider ids (NER-903).
    public static func tmdbID(in providerIDs: [String: String]?) -> Int? {
        providerIDs?
            .first { key, _ in key.lowercased() == "tmdb" }
            .flatMap { Int($0.value.trimmingCharacters(in: .whitespaces)) }
    }
}

/// What to say when an explicit request action fails (spec 6: the only place Seerr errors show).
public enum SeerrErrorMessage {

    /// Shown inline when the Requests page fails to load.
    public static let load = "Requests aren't available right now. Try again later."

    /// Shown inline when a title's request page fails to load.
    public static let loadTitle = "Couldn't load this title. Try again later."

    /// Shown when Seerr accepted a request but sent no request back (e.g. a 202 with
    /// "No seasons available to request"), and the title still looks requestable.
    public static let alreadyRequested = "This has already been requested."

    /// - Parameter statusCode: The HTTP status, or `nil` for a network failure.
    public static func request(statusCode: Int?) -> String {
        switch statusCode {
        case 403:
            "You don't have permission to request this."
        case 409:
            alreadyRequested
        case let code? where (400 ..< 500).contains(code):
            "Couldn't send the request (error \(code))."
        default:
            "Requests aren't available right now. Try again later."
        }
    }
}
