//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A season Seerr lists for a show that the Jellyfin series doesn't have (iOS part 3 spec §4b, R11, owner 19 Nov): a
/// dimmed chip in the season picker that shows a note, its Seerr status and, when it can be requested, Request.
public struct SeerrMissingSeason: Equatable, Sendable, Identifiable {

    public var number: Int
    /// Its Seerr state, or `nil` when nobody has asked for it.
    public var badge: SeerrBadge?
    /// Whether Request Season N is offered (`SeerrRequestRules.requestableSeasons`; never for a blocklisted show).
    public var canRequest: Bool

    public init(number: Int, badge: SeerrBadge? = nil, canRequest: Bool) {
        self.number = number
        self.badge = badge
        self.canRequest = canRequest
    }

    public var id: Int {
        number
    }

    /// The chip's title, as the request page's season picker names a season ("Season 3").
    public var title: String {
        SeerrSeasonChoice.season(number).title
    }

    /// Shown in place of the episode list.
    public var note: String {
        "Season \(number) isn't on the server."
    }

    public var requestTitle: String {
        "Request Season \(number)"
    }

    /// What VoiceOver reads for the chip: "Season 3, not on the server", then its status.
    public var accessibilityLabel: String {
        ["\(title), not on the server", badge?.title].compactMap(\.self).joined(separator: ", ")
    }
}

/// A chip in a show's season picker: one of the series' Jellyfin seasons (by its place in the list), or a missing one.
public enum SeasonPickerSlot: Equatable, Hashable, Sendable {
    case jellyfin(index: Int)
    case missing(seasonNumber: Int)
}

public enum SeerrMissingSeasons {

    /// Seerr's regular seasons (not specials) with no Jellyfin season of the same number, in season order, each with
    /// its Seerr state (`badge(forSeason:details:)`) and whether it can be requested. `jellyfinSeasonNumbers` are the
    /// series' seasons' `indexNumber`s; `nil` ones match nothing. A blocklisted show offers neither.
    public static func missing(jellyfinSeasonNumbers: [Int?], details: SeerrMediaDetails) -> [SeerrMissingSeason] {
        let owned = Set(jellyfinSeasonNumbers.compactMap(\.self))
        let listed = Set((details.seasons ?? []).map(\.seasonNumber).filter { $0 > 0 })
        let isBlocklisted = details.mediaInfo?.status == SeerrMediaStatus.blocklisted.rawValue
        let requestable = isBlocklisted ? [] : Set(SeerrRequestRules.requestableSeasons(details: details))

        return listed.subtracting(owned).sorted().map { number in
            SeerrMissingSeason(
                number: number,
                badge: isBlocklisted ? nil : badge(forSeason: number, details: details),
                canRequest: requestable.contains(number)
            )
        }
    }

    /// A season's Seerr state, worded as the request page words a title's (plan ruling P5):
    /// - a request that covers it (Seerr's duplicate rule, `SeerrRequestRules.isCovering`): that request's badge, with
    ///   the season's own status (Pending approval, Approved, Processing, Failed…);
    /// - otherwise the season's status (Pending approval, Processing, Partially available, Available);
    /// - otherwise a declined request for it: Declined (it can be asked for again);
    /// - otherwise none.
    /// 4K requests don't count: this client sends non-4K requests.
    static func badge(forSeason number: Int, details: SeerrMediaDetails) -> SeerrBadge? {
        let seasonStatus = details.mediaInfo?.seasons?.first { $0.seasonNumber == number }?.status
        let requests = (details.mediaInfo?.requests ?? []).filter { request in
            request.is4k != true && (request.seasons ?? []).contains { $0.seasonNumber == number }
        }

        if let covering = requests.first(where: SeerrRequestRules.isCovering) {
            return SeerrStatusMapping.badge(requestStatus: covering.status, mediaStatus: seasonStatus)
        }
        if let badge = SeerrStatusMapping.titleBadge(mediaStatus: seasonStatus) {
            return badge
        }
        if requests.contains(where: { $0.status == SeerrRequestStatus.declined.rawValue }) {
            return .declined
        }
        return nil
    }

    /// The season picker's chips: the Jellyfin seasons in their order, each missing season just before the first
    /// numbered Jellyfin season above it. Specials and unnumbered seasons keep their place; missing seasons above every
    /// numbered Jellyfin season go last.
    public static func pickerSlots(jellyfinSeasonNumbers: [Int?], missing: [Int]) -> [SeasonPickerSlot] {
        var pending = missing.sorted()[...]
        var slots: [SeasonPickerSlot] = []

        for (index, number) in jellyfinSeasonNumbers.enumerated() {
            if let number, number > 0 {
                while let next = pending.first, next < number {
                    slots.append(.missing(seasonNumber: next))
                    pending = pending.dropFirst()
                }
            }
            slots.append(.jellyfin(index: index))
        }

        return slots + pending.map { .missing(seasonNumber: $0) }
    }
}
