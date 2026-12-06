//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A track change from the phone that arrived while the TV was still loading (track selection spec, rule 5; the
/// Samsung's NER-1030). It's held for the item that was loading, then applied once the player can take it. The
/// latest change of each kind wins; a change for another item replaces the hold.
///
/// While a phone's Play is still being fetched, there's no player for it yet, and another title may still be playing.
/// A change then belongs to the Play (`expect(itemID:)`): it's held for the sent item and never reaches the title
/// that's playing (QA item 9).
public struct RemoteTrackHold: Equatable, Sendable {

    /// How long a Play counts as pending without being reported started or dropped: a backstop for a path that
    /// forgets to report.
    public static let pendingPlaySeconds: TimeInterval = 30

    public private(set) var itemID: String?
    public private(set) var picks = TrackPicks()
    /// The item a phone's Play is fetching, until it's reported started or dropped.
    public private(set) var pendingItemID: String?
    private var pendingUntil: Date?

    public init() {}

    public var isEmpty: Bool {
        picks.isEmpty
    }

    public mutating func hold(audio: Int? = nil, subtitle: Int? = nil, for itemID: String) {
        // Another item's changes don't carry over: its indexes belong to another file.
        if self.itemID.map({ !HouseholdRules.sameID($0, itemID) }) ?? true {
            self = RemoteTrackHold()
            self.itemID = itemID
        }

        if let audio {
            picks.audio = audio
        }

        if let subtitle {
            picks.subtitle = subtitle
        }
    }

    /// What to apply now that `itemID` can take track changes. Empties the hold either way: `nil` when nothing was
    /// held, or it was held for another item.
    public mutating func take(for itemID: String) -> TrackPicks? {
        defer { self = RemoteTrackHold() }

        guard !isEmpty, let held = self.itemID, HouseholdRules.sameID(held, itemID) else { return nil }

        return picks
    }

    /// A phone's Play of `itemID` is being fetched. Changes held for anything else are dropped, as is an earlier
    /// pending Play.
    public mutating func expect(itemID: String, now: Date = Date()) {
        self = RemoteTrackHold()
        self.itemID = itemID
        pendingItemID = itemID
        pendingUntil = now.addingTimeInterval(Self.pendingPlaySeconds)
    }

    /// Whether a Play is pending and within its deadline.
    public func isExpecting(now: Date = Date()) -> Bool {
        guard pendingItemID != nil, let pendingUntil else { return false }

        return now < pendingUntil
    }

    /// Holds a change for the pending Play's item. `false`, holding nothing, when no Play is pending.
    public mutating func holdForPendingPlay(audio: Int? = nil, subtitle: Int? = nil, now: Date = Date()) -> Bool {
        guard isExpecting(now: now), let pendingItemID else { return false }

        hold(audio: audio, subtitle: subtitle, for: pendingItemID)
        return true
    }

    /// The Play of `itemID` started its player: it's no longer pending, and what was held for it waits for its item
    /// to be ready (`take(for:)`). `false`, changing nothing, when `itemID` isn't the pending Play, such as a deep
    /// link or trailer played meanwhile.
    public mutating func started(itemID: String) -> Bool {
        guard let pendingItemID, HouseholdRules.sameID(pendingItemID, itemID) else { return false }

        self.pendingItemID = nil
        pendingUntil = nil
        return true
    }

    /// The Play of `itemID` was dropped: it and what was held for it are cleared. Another item's drop changes
    /// nothing.
    public mutating func dropped(itemID: String) {
        guard let pendingItemID, HouseholdRules.sameID(pendingItemID, itemID) else { return }

        self = RemoteTrackHold()
    }

    public mutating func clear() {
        self = RemoteTrackHold()
    }
}
