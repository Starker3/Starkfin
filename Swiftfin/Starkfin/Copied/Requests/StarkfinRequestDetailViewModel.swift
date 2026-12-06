//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Requests/StarkfinRequestDetailViewModel.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// The request detail page's data: one `movie/{id}` or `tv/{id}` fetch, and the request action.
@MainActor
final class StarkfinRequestDetailViewModel: ObservableObject {

    enum State {
        case loading
        case content(SeerrMediaDetails)
        case error(Error)
    }

    @Published
    private(set) var state: State = .loading
    /// The new request's badge. Once set, it replaces the Request button (spec 5.7). A show that may
    /// have seasons left re-reads the title instead, so the page shows what reopening it would: the
    /// request's status beside a Request button for the other seasons (NER-868 L2).
    @Published
    private(set) var requestedBadge: SeerrBadge?
    @Published
    private(set) var isRequesting = false
    /// Spec 6: Seerr errors show only here, after the user asked for something.
    @Published
    var actionError: Error?

    let seerr: SeerrConnection
    let mediaType: SeerrMediaType
    let tmdbID: Int

    init(seerr: SeerrConnection, mediaType: SeerrMediaType, tmdbID: Int) {
        self.seerr = seerr
        self.mediaType = mediaType
        self.tmdbID = tmdbID
    }

    var details: SeerrMediaDetails? {
        if case let .content(details) = state {
            return details
        }
        return nil
    }

    func load() async {
        if case .error = state {
            state = .loading
        }

        do {
            let details = try await seerr.client.details(mediaType, tmdbID: tmdbID)
            state = .content(details)
        } catch is CancellationError {
            return
        } catch {
            state = .error(error)
        }
    }

    /// Sends the request. For TV, `choice` is the season picker's pick.
    func request(_ choice: SeerrSeasonChoice = .all) async {
        guard let details, !isRequesting, requestedBadge == nil else { return }

        isRequesting = true
        defer { isRequesting = false }

        let body = SeerrRequestRules.body(mediaType: mediaType, details: details, choice: choice)

        do {
            if let created = try await seerr.client.request(body) {
                if let refreshed = await refreshedShowAfterRequest() {
                    state = .content(refreshed)
                } else {
                    requestedBadge = SeerrStatusMapping.badge(
                        requestStatus: created.status,
                        mediaStatus: created.media?.status
                    )
                }
            } else {
                await refreshAfterUnconfirmedRequest()
            }

            // Pages below this one don't reappear on tvOS when it's popped: tell them (`StarkfinRequestsView`).
            NotificationCenter.default.post(name: .starkfinSeerrRequestSent, object: nil)
        } catch {
            actionError = SeerrActionError(error)
        }
    }

    /// A show's details re-read after a confirmed request, or `nil` for a movie, a failed read, or a
    /// reply that doesn't show the request yet (no badge): then the request's own badge stands in. Bounded
    /// by the list timeout, so a hung Seerr can't hold "Requesting…" for a minute.
    private func refreshedShowAfterRequest() async -> SeerrMediaDetails? {
        guard mediaType == .tv,
              let refreshed = try? await seerr.client.details(mediaType, tmdbID: tmdbID, timeout: SeerrClient.listTimeout),
              SeerrRequestRules.options(mediaType: mediaType, details: refreshed).badge != nil
        else { return nil }

        return refreshed
    }

    /// Seerr answered 2xx without a request object (e.g. 202 "No seasons available to request"),
    /// so nothing may have been created. Never assume "Requested": reload the title and let its
    /// fresh state drive the badge and the Request button. If it still looks requestable, say so.
    private func refreshAfterUnconfirmedRequest() async {
        do {
            let refreshed = try await seerr.client.details(mediaType, tmdbID: tmdbID)
            state = .content(refreshed)

            if SeerrRequestRules.options(mediaType: mediaType, details: refreshed).canRequest {
                actionError = SeerrActionError(message: SeerrErrorMessage.alreadyRequested)
            }
        } catch is CancellationError {
            return
        } catch {
            // Keep the page as it was; the outcome is unknown, so don't claim either way.
            actionError = SeerrActionError(message: SeerrErrorMessage.request(statusCode: nil))
        }
    }
}
