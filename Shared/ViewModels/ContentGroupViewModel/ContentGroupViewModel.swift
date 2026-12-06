//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Foundation

@MainActor
@Stateful
final class ContentGroupViewModel<Provider: ContentGroupProvider>: ViewModel {

    @CasePathable
    enum Action {

        case refresh

        var transition: Transition {
            .to(.refreshing, then: .content)
                .whenBackground(.refreshing)
        }
    }

    enum BackgroundState {

        case refreshing
    }

    enum State {

        case content
        case error
        case initial
        case refreshing
    }

    @Published
    private(set) var groups: [any ContentGroup] = []

    private var candidateGroups: [any ContentGroup] = []
    private var groupCancellables = Set<AnyCancellable>()
    private var scheduledRebuild: Task<Void, Never>?
    #if os(tvOS)
    /// Starkfin: a rebuild held while something plays (`StarkfinPlaybackHold`).
    private var playbackHold: AnyCancellable?
    #endif
    private var needsGroupRebuild = true
    private var hasLoadedGroups = false

    var provider: Provider

    init(provider: Provider) {
        self.provider = provider
        super.init()

        provider.refreshRequests
            .sink { [weak self] in
                #if os(tvOS)
                // Starkfin: changes stored by this view model's own refresh are already on the page.
                // Rebuilding for them fetched the same items again, which reported changes again.
                guard !StarkfinOwnRefresh.isRunning(for: self) else { return }

                #endif
                #if os(iOS)
                // Starkfin for iOS: as on tvOS, changes stored by this view model's own refresh are already on the
                // page (`StarkfinOwnRefresh`, part 2 spec §1).
                guard !StarkfinOwnRefresh.isRunning(for: self) else { return }

                #endif
                self?.needsGroupRebuild = true
                self?.scheduleGroupRebuild()
            }
            .store(in: &cancellables)
    }

    deinit {
        scheduledRebuild?.cancel()
    }

    private func scheduleGroupRebuild() {
        guard state != .refreshing, hasLoadedGroups, needsGroupRebuild, scheduledRebuild == nil else { return }

        #if os(tvOS)
        // Starkfin: an episode's progress reports rebuilt its series page every few seconds behind the
        // player. Hold until playback ends, then rebuild once.
        let isHeld = StarkfinPlaybackHold.hold(&playbackHold) { [weak self] in
            self?.playbackHold = nil
            self?.scheduleGroupRebuild()
        }
        guard !isHeld else { return }

        #endif

        scheduledRebuild = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }

            self.scheduledRebuild = nil
            await self.background.refresh()
        }
    }

    func refreshIfNeeded(
        sinceLastDisappear interval: TimeInterval,
        staleThreshold: TimeInterval = 60
    ) {
        guard interval > staleThreshold || needsGroupRebuild else { return }

        background.refresh()
    }

    func refreshIfPendingChanges() {
        guard needsGroupRebuild else { return }

        background.refresh()
    }

    /// Starkfin (Apple TV and iOS): a background refresh that runs the provider again, as a change to the page's items
    /// does. A detail page back from the background missed the socket's changes, so its play target is asked for
    /// again (NER-1039 on iOS, NER-1042 on the Apple TV; `DetailComebackRules`).
    func starkfinRebuild() async {
        needsGroupRebuild = true
        #if os(tvOS)
        // Starkfin: scheduled as a socket change is, so it waits while something plays behind the page
        // (`StarkfinPlaybackHold`).
        scheduleGroupRebuild()
        #else
        await background.refresh()
        #endif
    }

    #if os(iOS)
    /// Starkfin for iOS: every group the provider made, in order, resolved or not. A Starkfin row whose fetch failed
    /// isn't resolved, but stays on its page with Retry (part 2 spec §4, `StarkfinGroupStack`).
    var starkfinCandidateGroups: [any ContentGroup] {
        candidateGroups
    }

    #endif

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        #if os(tvOS)
        // Starkfin: mark a rebuilding refresh as this view model's own (`StarkfinOwnRefresh`) and call
        // itself once inside the mark; that call skips this block and runs the refresh below. A refresh
        // that only reloads the groups' view models runs unmarked: it doesn't rerun the provider, so
        // changes it finds (a missed socket message) still need a rebuild for the Play button.
        let rebuilds = !StateTask.isBackground || needsGroupRebuild
        let owner: ObjectIdentifier? = rebuilds ? ObjectIdentifier(self) : nil
        if StarkfinOwnRefresh.owner != owner {
            return try await StarkfinOwnRefresh.$owner.withValue(owner) {
                try await self._refresh()
            }
        }

        #endif
        #if os(iOS)
        // Starkfin for iOS: the Apple TV's own-refresh mark, as in the tvOS block above (part 2 spec §1).
        let rebuilds = !StateTask.isBackground || needsGroupRebuild
        let owner: ObjectIdentifier? = rebuilds ? ObjectIdentifier(self) : nil
        if StarkfinOwnRefresh.owner != owner {
            return try await StarkfinOwnRefresh.$owner.withValue(owner) {
                try await self._refresh()
            }
        }

        #endif
        if !StateTask.isBackground {
            needsGroupRebuild = true
        }

        scheduledRebuild?.cancel()
        scheduledRebuild = nil

        let rebuildGroups = needsGroupRebuild
        needsGroupRebuild = false

        do {
            if rebuildGroups {
                try await fullRefresh()
            } else {
                await refreshViewModels(in: candidateGroups, inBackground: true)
                try Task.checkCancellation()
                resolveGroups()
            }
        } catch {
            needsGroupRebuild = needsGroupRebuild || rebuildGroups
            throw error
        }

        scheduleGroupRebuild()
    }

    private func resolveGroups() {
        let resolved = candidateGroups.filter(\._shouldBeResolved)

        if groups.map(\.id) != resolved.map(\.id) {
            groups = resolved
        }
    }

    private func uniqueViewModels(in groups: [any ContentGroup]) -> [any WithRefresh] {
        var seen = Set<ObjectIdentifier>()
        return groups.map { $0.viewModel as any WithRefresh }
            .filter { seen.insert(ObjectIdentifier($0 as AnyObject)).inserted }
    }

    private func observeGroups() {
        groupCancellables.removeAll()

        for case let viewModel as ViewModel in uniqueViewModels(in: candidateGroups) {
            viewModel.objectWillChange
                .receive(on: RunLoop.main)
                .sink { [weak self] in
                    self?.resolveGroups()
                }
                .store(in: &groupCancellables)
        }
    }

    private func refreshViewModels(in groups: [any ContentGroup], inBackground: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            for viewModel in uniqueViewModels(in: groups) {
                group.addTask {
                    if inBackground {
                        await viewModel.background.refresh()
                    } else {
                        await viewModel.refresh()
                    }
                }
            }
        }
    }

    private func fullRefresh() async throws {
        let newGroups = try await provider.makeGroups(environment: provider.environment)
        try Task.checkCancellation()

        await refreshViewModels(in: newGroups, inBackground: false)
        try Task.checkCancellation()

        candidateGroups = newGroups
        observeGroups()
        hasLoadedGroups = true

        // New groups may reuse IDs but own different view models
        groups = candidateGroups.filter(\._shouldBeResolved)
    }
}
