//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// What a profile's Jellyfin policy lets it see: everything on the policy that narrows the library (NER-1070). Kept
/// search suggestions carry the limits they were fetched under, and aren't shown once the profile's limits differ, so
/// a stricter age limit or a lost library never leaves older titles on a child's screen.
public struct ProfileContentLimits: Codable, Equatable, Sendable {

    public let maxParentalRating: Int?
    public let maxParentalSubRating: Int?
    /// Item kinds hidden when unrated (`UnratedItem` raw values).
    public let blockUnratedItems: [String]
    public let blockedTags: [String]
    public let allowedTags: [String]
    public let enableAllFolders: Bool
    public let enabledFolders: [String]
    public let blockedMediaFolders: [String]
    public let enableAllChannels: Bool
    public let enabledChannels: [String]
    public let blockedChannels: [String]

    /// A missing "all" flag counts as false.
    public init(
        maxParentalRating: Int?,
        maxParentalSubRating: Int?,
        blockUnratedItems: [String]?,
        blockedTags: [String]?,
        allowedTags: [String]?,
        enableAllFolders: Bool?,
        enabledFolders: [String]?,
        blockedMediaFolders: [String]?,
        enableAllChannels: Bool?,
        enabledChannels: [String]?,
        blockedChannels: [String]?
    ) {
        self.maxParentalRating = maxParentalRating
        self.maxParentalSubRating = maxParentalSubRating
        self.blockUnratedItems = Self.normalized(blockUnratedItems)
        self.blockedTags = Self.normalized(blockedTags)
        self.allowedTags = Self.normalized(allowedTags)
        self.enableAllFolders = enableAllFolders ?? false
        self.enabledFolders = Self.normalized(enabledFolders)
        self.blockedMediaFolders = Self.normalized(blockedMediaFolders)
        self.enableAllChannels = enableAllChannels ?? false
        self.enabledChannels = Self.normalized(enabledChannels)
        self.blockedChannels = Self.normalized(blockedChannels)
    }

    /// Lowercased, sorted and without repeats, so neither the server's order nor its casing counts as a change (tags
    /// match ignoring case on the server; IDs are hex).
    private static func normalized(_ values: [String]?) -> [String] {
        Array(Set((values ?? []).map { $0.lowercased() })).sorted()
    }
}

/// The titles Search last suggested to a profile on one device (NER-1070), with the content limits they were fetched
/// under. Search shows them as soon as it opens, then fetches fresh ones quietly and keeps those for the next time it
/// opens, so the page doesn't shift when they arrive. The server picks suggestions at random, so each fetch differs.
public struct SearchSuggestions: Codable, Equatable, Sendable {

    /// How many titles are kept: the number Search asks the server for.
    public static let limit = 10

    /// In the order the server gave them, trimmed, without blanks or repeats.
    public private(set) var titles: [String]

    /// The profile's limits when they were fetched; `nil` when they weren't known (or they were kept before limits
    /// were recorded), and then they're never shown from storage.
    public private(set) var limits: ProfileContentLimits?

    /// Tidies `titles`: each is trimmed, blanks and repeats (ignoring case and surrounding spaces) are dropped, and only
    /// the first `limit` are kept.
    public init(titles: [String] = [], limits: ProfileContentLimits? = nil) {
        var seen: Set<String> = []
        var kept: [String] = []

        for title in titles {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(Self.key(trimmed)).inserted else { continue }

            kept.append(trimmed)
            if kept.count == Self.limit {
                break
            }
        }

        self.titles = kept
        self.limits = limits
    }

    private enum CodingKeys: String, CodingKey {
        case titles
        case limits
    }

    /// Stored titles are read back through `init(titles:limits:)`, so a long, repeating or blank-holding list is tidied
    /// as it's read, and a missing one reads as empty.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            titles: container.decodeIfPresent([String].self, forKey: .titles) ?? [],
            limits: container.decodeIfPresent(ProfileContentLimits.self, forKey: .limits)
        )
    }

    public var isEmpty: Bool {
        titles.isEmpty
    }

    /// The `UserDefaults`-style field name the titles are stored under, per profile (its Jellyfin user), as for the
    /// search history.
    public static let storageField = "starkfinSearchSuggestions"

    private static func key(_ title: String) -> String {
        title.folding(options: [.caseInsensitive], locale: nil)
    }
}

/// The suggestions on Search's screen, the profile they belong to, and what to keep (NER-1070). Suggestions are
/// fetched as a profile, and the server filters them for it (a Kids profile's parental limits), so:
/// - they're only ever shown, or kept, for the profile they were fetched for: a fetch or policy read that finishes
///   after the profile changed is dropped;
/// - kept titles show at once only when they were fetched under the limits the device knows for the profile;
/// - the profile's policy is also read fresh when Search opens. As soon as that read shows the titles on screen were
///   fetched under other limits, they hide, whether or not the titles fetch has finished (or ever will);
/// - titles on screen stay when fresh ones arrive (the fresh ones are for the next opening), unless nothing is showing
///   or the titles on screen were fetched under other limits.
/// The view asks this model, and writes to storage only what `fetched` and `limitsRead` return.
public struct SearchSuggestionsScreen {

    /// The profile signed in now, read every time it's needed.
    private let currentUserID: () -> String?

    /// The profile the shown suggestions belong to; `nil` before Search opened for anyone.
    public private(set) var ownerID: String?
    public private(set) var shown = SearchSuggestions()

    /// The profile's limits as the device knew them when Search opened.
    private var knownLimits: ProfileContentLimits?
    /// The profile's limits as read fresh from the server since Search opened.
    private var freshLimits: ProfileContentLimits?
    /// This opening's fetched titles, labelled with the limits they were fetched under.
    private var latestFetch: SearchSuggestions?

    /// The limits fetched titles are labelled with: the fresh read's once it's in, the device's until then.
    private var currentLimits: ProfileContentLimits? {
        freshLimits ?? knownLimits
    }

    public init(currentUserID: @escaping () -> String?) {
        self.currentUserID = currentUserID
    }

    /// Search opens for `userID`, whose kept suggestions are `kept` and whose limits are `limits` as far as the device
    /// knows. Returns true when this is a new profile for the screen, so its titles should be fetched and its policy
    /// read fresh; false when the screen already belongs to that profile (nothing changes). Kept titles show only when
    /// they were fetched under exactly `limits`; with either unknown, nothing shows until the fetch arrives.
    public mutating func open(for userID: String, kept: SearchSuggestions, limits: ProfileContentLimits?) -> Bool {
        guard userID != ownerID else { return false }

        ownerID = userID
        knownLimits = limits
        freshLimits = nil
        latestFetch = nil
        if let limits, kept.limits == limits {
            shown = kept
        } else {
            shown = SearchSuggestions()
        }
        return true
    }

    /// The titles to show: none unless they belong to the profile signed in now.
    public var titles: [String] {
        guard let ownerID, ownerID == currentUserID() else { return [] }

        return shown.titles
    }

    /// A fetch started for `fetchedFor` finished with `titles`. Returns what to store under `fetchedFor` (labelled with
    /// the freshest limits known), or `nil` to drop the fetch: it's dropped unless `fetchedFor` is still the current
    /// profile and the screen's. The titles on screen stay, unless nothing is showing or they were fetched under other
    /// limits; then the fetched ones show at once.
    public mutating func fetched(_ titles: [String], for fetchedFor: String) -> SearchSuggestions? {
        guard isCurrent(fetchedFor) else { return nil }

        let fetched = SearchSuggestions(titles: titles, limits: currentLimits)
        latestFetch = fetched
        if shown.isEmpty || (currentLimits != nil && shown.limits != currentLimits) {
            shown = fetched
        }
        return fetched
    }

    /// The profile's policy, read fresh for `readFor`, gave `limits`. Titles on screen fetched under other limits are
    /// replaced at once: by this opening's fetched titles when they're in (the server filtered them under its current
    /// policy, whatever the device knew), otherwise by nothing until they arrive. Returns this opening's fetched titles
    /// relabelled with the fresh limits, to store again, when they were stored under other ones; otherwise `nil`. A read
    /// for another profile than the current one and the screen's, or without a policy, changes nothing.
    public mutating func limitsRead(_ limits: ProfileContentLimits?, for readFor: String) -> SearchSuggestions? {
        guard isCurrent(readFor), let limits else { return nil }

        freshLimits = limits

        var toStore: SearchSuggestions?
        if let latestFetch, latestFetch.limits != limits {
            let relabelled = SearchSuggestions(titles: latestFetch.titles, limits: limits)
            self.latestFetch = relabelled
            toStore = relabelled
        }

        if !shown.isEmpty, shown.limits != limits {
            shown = latestFetch ?? SearchSuggestions()
        }
        return toStore
    }

    private func isCurrent(_ userID: String) -> Bool {
        userID == currentUserID() && userID == ownerID
    }
}
