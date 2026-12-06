//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinRequestMoreButton.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin tvOS/Starkfin/Requests/StarkfinRequestDetailViewModel.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import Logging
import Observation
import StarkfinKit
import SwiftUI

/// Seerr's view of a series, for its detail page (part 3 spec §4 and §4b; plan ruling P3). One `tv/{id}` fetch serves
/// both "Request more seasons" (`canRequestMore`, the Apple TV's NER-903 check) and the seasons the server doesn't
/// have in the season picker. Without Seerr, a TMDB id or an answer within `SeerrClient.listTimeout`, `details` is
/// `nil` and the page shows neither, as the Apple TV's `canRequestMore` returns `false`.
@MainActor
@Observable
final class StarkfinSeriesSeerr {

    private static let logger = Logger.swiftfin()

    /// Seerr's `tv/{id}` for the series.
    private(set) var details: SeerrMediaDetails? {
        didSet {
            // A missing season Seerr no longer lists isn't in the picker any more: show the Jellyfin season again
            // (Jellyfin's seasons don't change with Seerr's answer, so only Seerr's list can drop it).
            if let selectedMissingSeason,
               details?.seasons?.contains(where: { $0.seasonNumber == selectedMissingSeason }) != true
            {
                self.selectedMissingSeason = nil
            }
        }
    }

    private(set) var tmdbID: Int?
    /// The Seerr user whose answer `details` is (`SeerrConnection.userID`).
    private var seerrUserID: Int?
    /// The missing season chosen in the season picker; `nil` while a Jellyfin season is shown.
    var selectedMissingSeason: Int?
    /// The season whose Request Season N is being sent.
    private(set) var requestingSeason: Int?
    /// Spec §6: Seerr errors show only after the user asked for something.
    var actionError: Error?
    /// A season's badge from Seerr's reply, when the re-read after its request failed.
    private var sentBadges: [Int: SeerrBadge] = [:]

    /// Whether Seerr has seasons of this series left to request (the Apple TV's `canRequestMore`).
    var canRequestMore: Bool {
        guard let details else { return false }

        return SeerrRequestRules.options(mediaType: .tv, details: details).requestableSeasons.isNotEmpty
    }

    /// The seasons Seerr lists that the series doesn't have (`SeerrMissingSeasons`). Empty without details.
    func missingSeasons(jellyfinSeasonNumbers: [Int?]) -> [SeerrMissingSeason] {
        guard let details else { return [] }

        return SeerrMissingSeasons.missing(jellyfinSeasonNumbers: jellyfinSeasonNumbers, details: details).map { season in
            guard let badge = sentBadges[season.number] else { return season }

            var sent = season
            sent.badge = badge
            sent.canRequest = false
            return sent
        }
    }

    /// Fetches the series' details, capped at `SeerrClient.listTimeout` (NER-903). Called by `StarkfinDetailActions`
    /// when the page opens and after any request. A re-check of the same series for the same Seerr user that gets no
    /// answer keeps the last one (an iOS addition: the season picker's missing seasons depend on it).
    func load(tmdbID: Int?, seerr: SeerrConnection?) async {
        guard let tmdbID, let seerr else {
            details = nil
            self.tmdbID = nil
            seerrUserID = nil
            sentBadges = [:]
            return
        }

        let fetched = try? await seerr.client.details(.tv, tmdbID: tmdbID, timeout: SeerrClient.listTimeout)
        guard !Task.isCancelled else { return }

        // Another series or another Seerr user: the last answer isn't for this one.
        if tmdbID != self.tmdbID || seerr.userID != seerrUserID {
            details = nil
            sentBadges = [:]
        }

        self.tmdbID = tmdbID
        seerrUserID = seerr.userID

        if let fetched {
            details = fetched
            sentBadges = [:]
            let seasons = SeerrRequestRules.options(mediaType: .tv, details: fetched).requestableSeasons
            Self.logger.info("Request more seasons: TMDB \(tmdbID) has \(seasons.count) season(s) left to request")
        } else if details != nil {
            Self.logger.info("Request more seasons: Seerr didn't answer for TMDB \(tmdbID); keeping its last answer")
        } else {
            Self.logger.info("Request more seasons: Seerr didn't answer for TMDB \(tmdbID)")
        }
    }

    /// Request Season N (spec §4b): that season alone, with no picker. Then the details are read again so the season
    /// shows its status, as the request page does for a show (NER-868 L2). A 2xx with no request (Seerr's 202 "No
    /// seasons available to request") that leaves the season open says "This has already been requested."
    func requestSeason(_ number: Int, seerr: SeerrConnection) async {
        guard let details, let tmdbID, requestingSeason == nil else { return }

        requestingSeason = number
        defer { requestingSeason = nil }

        let body = SeerrRequestRules.body(mediaType: .tv, details: details, choice: .season(number))

        do {
            let created = try await seerr.client.request(body)
            let refreshed = try? await seerr.client.details(.tv, tmdbID: tmdbID, timeout: SeerrClient.listTimeout)

            if let refreshed {
                self.details = refreshed
                sentBadges[number] = nil

                if created == nil, SeerrRequestRules.requestableSeasons(details: refreshed).contains(number) {
                    actionError = SeerrActionError(message: SeerrErrorMessage.alreadyRequested)
                }
            } else if let created {
                sentBadges[number] = SeerrStatusMapping.badge(requestStatus: created.status, mediaStatus: created.media?.status)
            } else {
                // The outcome is unknown: don't claim either way.
                actionError = SeerrActionError(message: SeerrErrorMessage.request(statusCode: nil))
            }

            NotificationCenter.default.post(name: .starkfinSeerrRequestSent, object: nil)
        } catch {
            actionError = SeerrActionError(error)
        }
    }
}

extension EnvironmentValues {

    /// The detail page's `StarkfinSeriesSeerr` (`StarkfinItemDetailView`). `nil` elsewhere.
    @Entry
    var starkfinSeriesSeerr: StarkfinSeriesSeerr? = nil
}
