//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Jellyfin's play commands the companion sends.
public enum CompanionPlayCommand: String, Equatable, Sendable {
    case playNow = "PlayNow"
    /// Jellyfin plays the title's children in a random order (a show's episodes, a collection's titles).
    case playShuffle = "PlayShuffle"
}

/// What a Play on the phone holds, as plain values (the app maps its `PlaybackIntent`).
public struct CompanionPlayInput: Equatable, Sendable {

    public var itemID: String?
    public var isShuffle: Bool
    /// The start the Play asked for: zero for Play from beginning; `nil` to resume.
    public var startTicks: Int?
    /// Where the title was left (Jellyfin's user data).
    public var savedPositionTicks: Int?
    /// The phone's Settings › Resume offset, in ticks.
    public var resumeOffsetTicks: Int
    /// The version chosen on the page; `nil` for the default.
    public var mediaSourceID: String?
    /// Tracks chosen before playing; `nil` leaves the TV's own choice (plan ruling P2).
    public var audioStreamIndex: Int?
    public var subtitleStreamIndex: Int?

    public init(
        itemID: String?,
        isShuffle: Bool = false,
        startTicks: Int? = nil,
        savedPositionTicks: Int? = nil,
        resumeOffsetTicks: Int = 0,
        mediaSourceID: String? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil
    ) {
        self.itemID = itemID
        self.isShuffle = isShuffle
        self.startTicks = startTicks
        self.savedPositionTicks = savedPositionTicks
        self.resumeOffsetTicks = resumeOffsetTicks
        self.mediaSourceID = mediaSourceID
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
    }
}

/// The `POST /Sessions/{id}/Playing` a Play sends to a TV (spec §1).
public struct CompanionPlayRequest: Equatable, Sendable {

    public var command: CompanionPlayCommand
    public var itemIDs: [String]
    public var startPositionTicks: Int?
    public var mediaSourceID: String?
    public var audioStreamIndex: Int?
    public var subtitleStreamIndex: Int?

    public init(
        command: CompanionPlayCommand,
        itemIDs: [String],
        startPositionTicks: Int? = nil,
        mediaSourceID: String? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil
    ) {
        self.command = command
        self.itemIDs = itemIDs
        self.startPositionTicks = startPositionTicks
        self.mediaSourceID = mediaSourceID
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
    }
}

/// What a Play sends (spec §1; plan rulings P2 and P3): the same title, start, version and chosen tracks the phone
/// would use. An episode's TV carries on with the next episodes itself.
public enum CompanionPlayRules {

    /// `nil` without an item id.
    public static func request(for input: CompanionPlayInput) -> CompanionPlayRequest? {
        guard let itemID = input.itemID?.trimmingCharacters(in: .whitespacesAndNewlines), !itemID.isEmpty else { return nil }

        if input.isShuffle {
            return CompanionPlayRequest(command: .playShuffle, itemIDs: [itemID])
        }

        return CompanionPlayRequest(
            command: .playNow,
            itemIDs: [itemID],
            startPositionTicks: startPositionTicks(for: input),
            mediaSourceID: input.mediaSourceID.flatMap { $0.isEmpty ? nil : $0 },
            audioStreamIndex: input.audioStreamIndex.flatMap { $0 >= 0 ? $0 : nil },
            subtitleStreamIndex: input.subtitleStreamIndex.flatMap { $0 >= -1 ? $0 : nil }
        )
    }

    /// Always sent (Starkfin-other starts at 0 without one): the start asked for; else where the title was left, less
    /// the resume offset; else 0. Never below 0.
    public static func startPositionTicks(for input: CompanionPlayInput) -> Int {
        if let start = input.startTicks {
            return max(0, start)
        }
        guard let saved = input.savedPositionTicks, saved > 0 else { return 0 }

        return max(0, saved - max(0, input.resumeOffsetTicks))
    }
}
