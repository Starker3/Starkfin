//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

struct ResumeItemsLibrary: BaseItemKindLibrary {

    let mediaTypes: [MediaType]
    /// Limits results to one library. `nil` means all libraries (upstream behaviour).
    let parentID: String?
    let parent: TitledLibraryParent

    var libraryItemTypes: [BaseItemKind] {
        mediaTypes.flatMap(\.supportedLibraryItemTypes)
    }

    init(mediaTypes: [MediaType] = [.video], parentID: String? = nil) {
        self.mediaTypes = mediaTypes
        self.parentID = parentID
        // A distinct parent id per scope keeps stored layouts and route ids from colliding.
        self.parent = .init(
            displayTitle: L10n.continue,
            id: parentID.map { "continue-watching-\($0)" } ?? "continue-watching"
        )
    }

    func shouldRefreshForUserDataChange(environment: Empty) -> Bool {
        true
    }

    func retrievePage(
        environment: Empty,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = Paths.GetResumeItemsParameters()
        parameters.enableUserData = true
        parameters.fields = PosterSubtitleField.itemFields
        parameters.limit = pageState.pageSize
        parameters.mediaTypes = mediaTypes
        parameters.parentID = parentID
        parameters.startIndex = pageState.pageOffset
        parameters.userID = pageState.userSession.user.id

        let request = Paths.getResumeItems(parameters: parameters)
        let response = try await pageState.userSession.client.send(request)

        return try pageState.items(from: response)
    }

    // Starkfin (NER-942): a title you're rewatching is marked played and has a resume point. The server lists
    // it as Continue Watching (as the web and Samsung apps show), so keep it while it has a position. Upstream's
    // `.isResumable` also requires "not played", which hid it. A finished rewatch resets the position to 0 and
    // drops out. A missing position can't disqualify a partial response, as in `matches`.
    func includes(_ element: ItemEntry, environment: Empty) -> Bool {
        element.item.confirmedUserData.map { $0.playbackPositionTicks != 0 } != false
    }
}

private extension MediaType {

    var supportedLibraryItemTypes: [BaseItemKind] {
        switch self {
        case .audio:
            [.audio, .musicAlbum]
        case .video:
            [.episode, .movie, .video]
        case .book:
            [.book]
        case .photo:
            [.photo]
        case .unknown:
            []
        }
    }
}
