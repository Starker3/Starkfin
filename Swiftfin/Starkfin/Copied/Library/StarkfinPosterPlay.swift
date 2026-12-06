//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Library/StarkfinPosterPlay.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import Foundation
import JellyfinAPI
import SwiftUI

/// What a poster plays when it's played straight from a row (NER-890, NER-891): a movie or episode
/// itself, resuming where it left off; a series its next-up episode, else the one in progress, else
/// the first; a season the one in progress, else its first. The same choice as the item page's Play
/// (`ItemContentGroupProvider.resolvePlaybackIntent`, which is private to that page).
enum StarkfinPosterPlay {

    /// The item behind a poster, when it's a Jellyfin item.
    @MainActor
    static func item(from poster: Any) -> BaseItemDto? {
        switch poster {
        case let item as BaseItemDto:
            item
        case let entry as ItemEntry:
            entry.snapshot
        case let any as AnyPoster:
            item(from: any._poster)
        default:
            nil
        }
    }

    /// Whether the poster can be played straight away.
    static func canPlay(_ item: BaseItemDto) -> Bool {
        item.isPlayable || item.type == .series || item.type == .season
    }

    @MainActor
    static func intent(for item: BaseItemDto, fromBeginning: Bool = false) async -> PlaybackIntent? {
        guard let userSession = Container.shared.currentUserSession() else { return nil }

        do {
            let intent: PlaybackIntent?

            switch item.type {
            case .series, .season:
                guard let target = try await target(in: item, userSession: userSession) else { return nil }

                let entry = try await userSession.getFullItem(target)
                intent = withExtendedLifetime(entry) {
                    entry.snapshot.getPlaybackIntent(userSession: userSession)
                }

            default:
                intent = item.isPlayable ? item.getPlaybackIntent(userSession: userSession) : nil
            }

            guard var intent else { return nil }

            if fromBeginning {
                intent.configuration.startSeconds = .zero
            }

            return intent
        } catch {
            userSession.itemActionErrors.send(error)
            return nil
        }
    }

    @MainActor
    private static func target(in item: BaseItemDto, userSession: UserSession) async throws -> BaseItemDto? {
        if item.type == .series {
            var parameters = Paths.GetNextUpParameters()
            parameters.seriesID = item.id

            if let nextUp = try await userSession.client.send(Paths.getNextUp(parameters: parameters)).value.items?.first,
               !nextUp.isMissing
            {
                return nextUp
            }
        }

        var resume = Paths.GetResumeItemsParameters()
        resume.limit = 1
        resume.parentID = item.id

        if let inProgress = try await userSession.client.send(Paths.getResumeItems(parameters: resume)).value.items?.first {
            return inProgress
        }

        var first = Paths.GetItemsParameters()
        first.includeItemTypes = [.episode]
        first.isMissing = false
        first.isRecursive = true
        first.limit = 1
        first.parentID = item.id
        first.sortOrder = [.ascending]

        return try await userSession.client.send(Paths.getItems(parameters: first)).value.items?.first
    }
}

extension EnvironmentValues {

    /// Play/Pause on a focused poster plays it (NER-890). The player turns it off for its panels.
    @Entry
    var starkfinPosterPlay: Bool = true
}
