//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SeerrStatusTests {

    @Test
    func `badge titles match the spec`() {
        #expect(SeerrBadge.allCases.map(\.title) == [
            "Pending approval",
            "Requested",
            "Approved",
            "Declined",
            "Failed",
            "Processing",
            "Partially available",
            "Available",
            "Removed",
        ])
    }

    @Test
    func `waiting and declined requests show their own state`() {
        #expect(SeerrStatusMapping.badge(requestStatus: 1, mediaStatus: 2) == .pendingApproval)
        #expect(SeerrStatusMapping.badge(requestStatus: 1, mediaStatus: 4) == .pendingApproval)
        #expect(SeerrStatusMapping.badge(requestStatus: 3, mediaStatus: 1) == .declined)
        #expect(SeerrStatusMapping.badge(requestStatus: 3, mediaStatus: nil) == .declined)
    }

    @Test
    func `approved requests follow the title`() {
        #expect(SeerrStatusMapping.badge(requestStatus: 2, mediaStatus: 2) == .approved)
        #expect(SeerrStatusMapping.badge(requestStatus: 2, mediaStatus: nil) == .approved)
        #expect(SeerrStatusMapping.badge(requestStatus: 2, mediaStatus: 3) == .processing)
        #expect(SeerrStatusMapping.badge(requestStatus: 2, mediaStatus: 4) == .partiallyAvailable)
        #expect(SeerrStatusMapping.badge(requestStatus: 2, mediaStatus: 5) == .available)
    }

    @Test
    func `failed requests say so unless the title arrived anyway`() {
        #expect(SeerrStatusMapping.badge(requestStatus: 4, mediaStatus: 2) == .failed)
        #expect(SeerrStatusMapping.badge(requestStatus: 4, mediaStatus: nil) == .failed)
        #expect(SeerrStatusMapping.badge(requestStatus: 4, mediaStatus: 3) == .failed)
        #expect(SeerrStatusMapping.badge(requestStatus: 4, mediaStatus: 4) == .partiallyAvailable)
        #expect(SeerrStatusMapping.badge(requestStatus: 4, mediaStatus: 5) == .available)
        #expect(SeerrBadge.failed.title == "Failed")
        #expect(SeerrBadge.failed.systemImage == "exclamationmark.triangle")
        #expect(SeerrBadge.failed.tone == .neutral)
        #expect(!SeerrBadge.failed.isInLibrary)
    }

    @Test
    func `completed requests`() {
        #expect(SeerrStatusMapping.badge(requestStatus: 5, mediaStatus: 5) == .available)
        #expect(SeerrStatusMapping.badge(requestStatus: 5, mediaStatus: nil) == .available)
    }

    @Test
    func `a completed request whose title was deleted says removed and opens its request page`() {
        // NER-868 L9: grey, and not in the library, so the card opens the request page.
        #expect(SeerrStatusMapping.badge(requestStatus: 5, mediaStatus: 7) == .removed)
        #expect(SeerrBadge.removed.title == "Removed")
        #expect(SeerrBadge.removed.tone == .neutral)
        #expect(!SeerrBadge.removed.isInLibrary)
        // Only a completed request: an approved one for a deleted title keeps its own state.
        #expect(SeerrStatusMapping.badge(requestStatus: 2, mediaStatus: 7) == .approved)
        #expect(SeerrStatusMapping.badge(requestStatus: 5, mediaStatus: 4) == .partiallyAvailable)
    }

    @Test
    func `search labels`() {
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: nil) == nil)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 1) == nil)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 2) == .requested)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 3) == .processing)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 4) == .partiallyAvailable)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 5) == .available)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 6) == nil)
        #expect(SeerrStatusMapping.searchBadge(mediaStatus: 7) == nil)
    }

    @Test
    func `title badge says pending approval`() {
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 2) == .pendingApproval)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 3) == .processing)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 1) == nil)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: nil) == nil)
    }

    @Test
    func `title badge says failed when every open request failed`() {
        let failed = SeerrMediaRequest(id: 1, status: 4)
        let declined = SeerrMediaRequest(id: 2, status: 3)
        let approved = SeerrMediaRequest(id: 3, status: 2)

        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 3, requests: [failed]) == .failed)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 2, requests: [failed, declined]) == .failed)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 3, requests: [failed, approved]) == .processing)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 3, requests: [declined]) == .processing)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 3, requests: []) == .processing)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 4, requests: [failed]) == .partiallyAvailable)
        #expect(SeerrStatusMapping.titleBadge(mediaStatus: 5, requests: [failed]) == .available)
    }

    @Test
    func `detail page shows a failed request as failed`() {
        let details = SeerrMediaDetails(
            id: 438_631,
            mediaInfo: SeerrMediaInfo(status: 3, requests: [SeerrMediaRequest(id: 1, status: 4)])
        )

        #expect(SeerrRequestRules.options(mediaType: .movie, details: details).badge == .failed)
    }

    @Test
    func `only available titles are in the library`() {
        #expect(SeerrBadge.allCases.filter(\.isInLibrary) == [.partiallyAvailable, .available])
        #expect(SeerrBadge.available.tone == .success)
        #expect(SeerrBadge.processing.tone == .accent)
        #expect(SeerrBadge.pendingApproval.tone == .neutral)
    }
}
