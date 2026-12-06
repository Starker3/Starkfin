//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import JellyfinAPI
import SwiftUI

/// The hero at the top of Home. It bleeds to the top edge and scrolls with the rows.
struct StarkfinHeroGroup: ContentGroup {

    /// The hero's scroll anchor: focus entering the first row scrolls Home here.
    static let scrollAnchorID = "starkfin-home-hero-top"

    let id: String
    let viewModel: StarkfinHeroCandidates

    var _shouldBeResolved: Bool {
        viewModel.hasContent
    }

    init(
        id: String,
        resume: PagingLibraryViewModel<ResumeItemsLibrary>,
        latest: [PagingLibraryViewModel<LatestInLibrary>],
        rows: [StarkfinHomeRowReference]
    ) {
        self.id = id
        self.viewModel = StarkfinHeroCandidates(resume: resume, latest: latest, rows: rows)
    }

    func body(with viewModel: StarkfinHeroCandidates) -> some View {
        // A reader inside Home's scroll view (upstream `ContentGroupView`) can still scroll it, so
        // no Shared edit is needed to bring the hero back.
        ScrollViewReader { proxy in
            StarkfinHeroView(candidates: viewModel) {
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(Self.scrollAnchorID, anchor: .top)
                }
            }
            .id(Self.scrollAnchorID)
        }
        .preference(
            key: ContentGroupCustomizationKey.self,
            value: .ignoreSafeAreaTop
        )
    }
}

extension FocusedValues {

    /// The id of the Home row that holds focus (set by `StarkfinHomeRowGroup`).
    @Entry
    var starkfinHomeRowID: String?
}

/// A Home row: upstream's group, unchanged, that also publishes its id while focus is inside it,
/// so the hero can tell when focus enters the first row.
struct StarkfinHomeRowGroup<Base: ContentGroup>: ContentGroup {

    let base: Base

    var id: String {
        base.id
    }

    var viewModel: Base.ViewModel {
        base.viewModel
    }

    var _shouldBeResolved: Bool {
        base._shouldBeResolved
    }

    func body(with viewModel: Base.ViewModel) -> some View {
        base.body(with: viewModel)
            .focusedValue(\.starkfinHomeRowID, base.id)
    }
}

/// What the hero needs to know about a Home row: its id, whether it shows (empty rows are hidden,
/// like upstream's `PosterGroup`), whether it is a portrait poster row (taller), and when its items
/// change.
struct StarkfinHomeRowReference {

    let id: String
    let isPortrait: Bool
    let hasItems: @MainActor () -> Bool
    let changes: AnyPublisher<Void, Never>

    init(_ group: PosterGroup<some PagingLibrary>) {
        let viewModel = group.viewModel

        self.id = group.id
        self.isPortrait = group.posterDisplayType == .portrait
        self.hasItems = { viewModel.elements.isNotEmpty }
        self.changes = viewModel.objectWillChange.map { _ in }.eraseToAnyPublisher()
    }
}

/// Supplies the hero's default item from rows the Home provider already loads.
/// Refreshing is a no-op: the row groups own these view models and refresh them.
final class StarkfinHeroCandidates: ViewModel, WithRefresh {

    let resume: PagingLibraryViewModel<ResumeItemsLibrary>
    let latest: [PagingLibraryViewModel<LatestInLibrary>]
    let rows: [StarkfinHomeRowReference]

    init(
        resume: PagingLibraryViewModel<ResumeItemsLibrary>,
        latest: [PagingLibraryViewModel<LatestInLibrary>],
        rows: [StarkfinHomeRowReference]
    ) {
        self.resume = resume
        self.latest = latest
        self.rows = rows

        super.init()

        // `rows` holds every Home row, including the resume and latest rows.
        Publishers.MergeMany(rows.map(\.changes))
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    /// The row right below the hero (the first one with items).
    var firstRowID: String? {
        HeroSelection.firstRowID(rows.map { (id: $0.id, hasItems: $0.hasItems()) })
    }

    /// Whether the row right below the hero shows portrait posters (the hero is shorter then).
    var isFirstRowPortrait: Bool {
        guard let firstRowID else { return false }

        return rows.first { $0.id == firstRowID }?.isPortrait ?? false
    }

    /// First Continue Watching item, else the first item of the first non-empty Recently Added row.
    var defaultItem: BaseItemDto? {
        let firstResume = resume.elements.first
        let firstLatest = latest.map(\.elements.first)

        guard let id = HeroSelection.defaultItemID(
            firstResumeID: firstResume?.itemID,
            firstLatestIDs: firstLatest.map { $0?.itemID }
        ) else { return nil }

        if let firstResume, firstResume.itemID == id {
            return firstResume.snapshot
        }

        return firstLatest.compactMap(\.self).first { $0.itemID == id }?.snapshot
    }

    var hasContent: Bool {
        defaultItem != nil
    }

    func refresh() {}

    func refresh() async {}
}
