//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import Defaults
import JellyfinAPI
import StarkfinKit
import SwiftUI

extension SearchHistory: @retroactive Defaults.Serializable {}
extension SearchHistory: Storable {}
extension SearchSuggestions: @retroactive Defaults.Serializable {}
extension SearchSuggestions: Storable {}

extension StoredValues.Keys.User {

    /// The profile's recent searches on this device (NER-1060).
    static func starkfinSearchHistory(id: String) -> StoredValues.Key<SearchHistory> {
        StoredValues.Keys.UserKey(ownerID: id, field: SearchHistory.storageField, default: SearchHistory())
    }

    /// The suggestions Search last fetched for the profile on this device, shown when Search next opens (NER-1070).
    static func starkfinSearchSuggestions(id: String) -> StoredValues.Key<SearchSuggestions> {
        StoredValues.Keys.UserKey(ownerID: id, field: SearchSuggestions.storageField, default: SearchSuggestions())
    }
}

extension ProfileContentLimits {

    /// The parts of a Jellyfin user's policy that narrow what they see (NER-1070); `nil` without a policy.
    init?(policy: UserPolicy?) {
        guard let policy else { return nil }

        self.init(
            maxParentalRating: policy.maxParentalRating,
            maxParentalSubRating: policy.maxParentalSubRating,
            blockUnratedItems: policy.blockUnratedItems?.map(\.rawValue),
            blockedTags: policy.blockedTags,
            allowedTags: policy.allowedTags,
            enableAllFolders: policy.enableAllFolders,
            enabledFolders: policy.enabledFolders,
            blockedMediaFolders: policy.blockedMediaFolders,
            enableAllChannels: policy.enableAllChannels,
            enabledChannels: policy.enabledChannels,
            blockedChannels: policy.blockedChannels
        )
    }
}

extension EnvironmentValues {

    /// Set by Search on its results and its "Not in your library" row: called when a result is opened, or played from
    /// a card's menu, so the search that found it is saved (NER-1060). Filters, Media info and Go to series don't
    /// call it. `nil` anywhere else.
    @Entry
    var starkfinDidOpenSearchResult: (() -> Void)? = nil
}

/// Search's page while the box is empty: the recent searches, then the suggestions, in one column of rows (NER-1069).
/// The column is at most 800 pt wide and centred on the page, with its contents aligned left. Every row is as wide
/// as the column: the Apple TV's focus engine moves Up and Down to the button below or above the focused one, so rows
/// of different widths (a narrow, left-aligned "Clear search history" above narrow, centred suggestions) left Down with
/// nothing under it, or sent it to whichever suggestion was long enough to reach under it (NER-1068).
struct StarkfinSearchEmptyBox: View {

    let history: [String]
    let suggestions: [String]
    let selectHistory: (String) -> Void
    let removeHistory: (String) -> Void
    let clearHistory: () -> Void
    let selectSuggestion: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UIDevice.isTV ? 48 : 28) {
            if history.isNotEmpty {
                StarkfinSearchHistoryList(
                    entries: history,
                    select: selectHistory,
                    remove: removeHistory,
                    clear: clearHistory
                )
            }

            if suggestions.isNotEmpty {
                StarkfinSearchSuggestionsList(titles: suggestions, select: selectSuggestion)
            }
        }
        .frame(maxWidth: 800, alignment: .leading)
        .frame(maxWidth: .infinity)
        .edgePadding(.horizontal)
        .padding(.vertical, 12)
    }
}

/// Search's recent searches (NER-1060): newest first, choosing one runs it again. On the Apple TV, holding Select on an
/// entry opens the card menu's way to remove it; on iPhone and iPad a long press does. "Clear search history" ends the
/// list.
struct StarkfinSearchHistoryList: View {

    let entries: [String]
    let select: (String) -> Void
    let remove: (String) -> Void
    let clear: () -> Void

    var body: some View {
        StarkfinSearchListSection(title: L10n.starkfinSearchHistoryHeader) {
            ForEach(entries, id: \.self) { entry in
                StarkfinSearchListRow(title: entry, systemImage: "clock.arrow.circlepath") {
                    select(entry)
                }
                .foregroundStyle(.primary)
                .contextMenu {
                    Button(role: .destructive) {
                        remove(entry)
                    } label: {
                        Label(L10n.starkfinSearchHistoryRemove, systemImage: "trash")
                    }
                }
            }

            StarkfinSearchListRow(title: L10n.starkfinSearchHistoryClear, role: .destructive) {
                clear()
            }
            .foregroundStyle(.secondary)
        }
    }
}

/// Search's suggestions under the recent searches (NER-1069): titles from the library, in the accent colour and
/// without the history's clock, so they don't read as searches made before. Choosing one searches for it.
struct StarkfinSearchSuggestionsList: View {

    @Default(.accentColor)
    private var accentColor

    let titles: [String]
    let select: (String) -> Void

    var body: some View {
        StarkfinSearchListSection(title: L10n.starkfinSearchSuggestionsHeader) {
            ForEach(titles, id: \.self) { title in
                StarkfinSearchListRow(title: title) {
                    select(title)
                }
                .foregroundStyle(accentColor)
            }
        }
    }
}

/// A header and its rows, the same for the recent searches and the suggestions.
private struct StarkfinSearchListSection<Rows: View>: View {

    let title: String

    @ViewBuilder
    let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: UIDevice.isTV ? 20 : 12) {
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
                // Clear of the first row's focus highlight on the Apple TV.
                .padding(.bottom, UIDevice.isTV ? 8 : 0)

            rows
        }
    }
}

/// One row of Search's empty-box lists: as wide as the column, its text on the left.
private struct StarkfinSearchListRow: View {

    let title: String
    var systemImage: String?
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: 12) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }

                Text(title)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        #if os(tvOS)
        .buttonStyle(.plain)
        #endif
    }
}
