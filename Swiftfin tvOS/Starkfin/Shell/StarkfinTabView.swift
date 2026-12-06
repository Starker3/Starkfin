//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Defaults
import FactoryKit
import StarkfinKit
import SwiftUI

struct StarkfinTabView: View {

    /// Sidebar avatar size in points.
    private static let profileAvatarSize: CGFloat = 44

    /// For the sidebar avatar's bitmap. `UITraitCollection.current` isn't reliable inside a task (review N6).
    @Environment(\.displayScale)
    private var displayScale

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    /// The profile lock (NER-935): a lock beside the locked profile's name in the sidebar.
    @Default(.starkfinProfileLock)
    private var profileLock

    /// Asks for the PIN when the locked profile's tab is chosen (NER-935).
    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    /// The unlock prompt is open, so a second choice of the profile tab doesn't open another (NER-935).
    @State
    private var isUnlocking = false

    /// The unlock prompt's wait message (NER-935).
    @State
    private var unlockError: Error?

    @State
    private var profileAvatar: UIImage?

    /// My profile's avatar choice, so the sidebar follows it.
    @StoredValue
    private var builtInAvatarID: String

    @StateObject
    private var tabCoordinator: TabCoordinator

    /// Presents the tabs' sheet and full-screen routes above the `TabView` (`NavigationCoordinator.starkfinPresenter`).
    @StateObject
    private var presenter: NavigationCoordinator

    /// A player waiting for what `presenter` shows to finish dismissing (see `presentPlayer`).
    @State
    private var pendingPlayer: NavigationRoute?

    /// An item page waiting for the player it replaces to finish dismissing (`showReplacingPlayer`).
    @State
    private var pendingPage: NavigationRoute?

    /// Tabs built from libraries or Seerr that arrived after the shell, waiting for a moment when
    /// nothing is presented and no tab that goes is in use (`applyPendingTabs`).
    @State
    private var pendingTabs: [TabItem]?

    /// Whether the profile has a favourite: the sidebar's Favorites entry shows only then (NER-1003).
    @StateObject
    private var favorites: StarkfinFavoritesProbe

    private let libraries: [StarkfinLibrary]
    private let profileType: ProfileType
    private let userSession: UserSession?
    private let seerr: SeerrConnection?

    init(libraries: [StarkfinLibrary], userSession: UserSession?, profileType: ProfileType, seerr: SeerrConnection?) {
        self.libraries = libraries
        self.profileType = profileType
        self.userSession = userSession
        self.seerr = seerr
        _builtInAvatarID = StoredValue(.User.starkfinAvatar(id: userSession?.user.id ?? ""))
        _favorites = StateObject(wrappedValue: StarkfinFavoritesProbe(userSession: userSession))
        let presenter = NavigationCoordinator()
        _presenter = StateObject(wrappedValue: presenter)
        _tabCoordinator = StateObject(
            wrappedValue: Self.makeTabCoordinator(
                tabs: Self.makeTabItems(
                    libraries: libraries,
                    userSession: userSession,
                    profileType: profileType,
                    seerr: seerr,
                    hasFavorites: false
                ),
                presenter: presenter
            )
        )
    }

    /// What the tab list is built from. A change means tabs to add or remove.
    private var tabsKey: [String] {
        libraries.map(\.id) + [
            seerr == nil ? "no-requests" : "requests",
            favorites.hasFavorites ? "favorites" : "no-favorites",
        ]
    }

    private static func makeTabItems(
        libraries: [StarkfinLibrary],
        userSession: UserSession?,
        profileType: ProfileType,
        seerr: SeerrConnection?,
        hasFavorites: Bool
    ) -> [TabItem] {
        // Upstream's `TabItem.contentGroup(provider:)`, plus show-named episode cards (walkthrough fix).
        let homeProvider = StarkfinHomeProvider(showsFavorites: true)
        let home = TabItem(id: homeProvider.id, title: homeProvider.displayTitle, systemImage: "house.fill") {
            ContentGroupView(provider: homeProvider)
                .environment(\.starkfinEpisodeCardLabels, true)
                // Moving along the first row keeps the hero in place (inherited by Home's scroll view).
                .scrollTargetBehavior(StarkfinHomeScrollBehavior())
        }
        let sections = SidebarLayout.sections(isRequestsAvailable: seerr != nil)

        return sections.flatMap { section -> [TabItem] in
            switch section {
            case .profile:
                [
                    TabItem.starkfinProfile(
                        username: userSession?.user.username ?? L10n.profile,
                        currentUserID: userSession?.user.id,
                        profileType: profileType,
                        homeTabID: home.id
                    ),
                ]

            case .home:
                [home]

            case .search:
                [TabItem.search]

            case .libraries:
                // Favorites follows the libraries while the profile has one (owner 21 Nov, NER-1003).
                (libraries.isEmpty ? [TabItem.media] : libraries.map(\.tabItem))
                    + (hasFavorites ? [TabItem.starkfinFavorites] : [])

            case .requests:
                seerr.map {
                    [TabItem.starkfinRequests(seerr: $0, showsDiscover: SeerrDiscoverRules.showsRows(for: profileType))]
                } ?? []

            case .settings:
                [TabItem.starkfinSettings(profileType: profileType)]
            }
        }
    }

    private static func makeTabCoordinator(tabs: [TabItem], presenter: NavigationCoordinator) -> TabCoordinator {
        let coordinator = TabCoordinator { tabs }

        // Open on Home, not on the profile tab at the top of the sidebar.
        coordinator.selectedTabID = StarkfinHomeProvider().id

        for tab in coordinator.tabs {
            prepare(tab, presenter: presenter)
        }
        return coordinator
    }

    /// Detail and other pushed pages stay inside their tab, so Left can still open the sidebar.
    /// Settings keeps upstream's full-screen pages: the sidebar pill doesn't follow its root's
    /// Form, so once hidden on a pushed page it wouldn't come back there. They're presented from
    /// `presenter` too, so a remote player dismisses them first (`presentPlayer`): a page presented
    /// inside the `TabView` would stop the player from presenting at all.
    private static func prepare(_ tab: TabCoordinator.TabData, presenter: NavigationCoordinator) {
        tab.coordinator.pushesInStack = tab.item.id != TabItem.settings.id
        tab.coordinator.starkfinPresenter = presenter
    }

    private var isPresenting: Bool {
        presenter.presentedFullScreen != nil || presenter.presentedSheet != nil
    }

    /// Puts the pending tabs in place once `ShellTabUpdate` allows it: nothing presented, and no tab
    /// that goes selected or with pages pushed. Tabs whose id stays keep their coordinator, so their
    /// stack, scroll position and loaded content survive; only new tabs are built. Runs when the tabs
    /// change and whenever the shell may have gone quiet (a cover dismissed, the selection moved).
    private func applyPendingTabs() {
        guard let pendingTabs else { return }

        let current = tabCoordinator.tabs
        let currentIDs = current.map(\.item.id)
        let newIDs = pendingTabs.map(\.id)

        guard currentIDs != newIDs else {
            self.pendingTabs = nil
            return
        }
        guard ShellTabUpdate.canApply(
            currentTabIDs: currentIDs,
            newTabIDs: newIDs,
            selectedTabID: tabCoordinator.selectedTabID,
            pushedTabIDs: Set(current.filter { !$0.coordinator.path.isEmpty }.map(\.item.id)),
            isPresenting: isPresenting
        ) else { return }

        self.pendingTabs = nil

        let existing = Dictionary(current.map { ($0.item.id, $0) }, uniquingKeysWith: { first, _ in first })
        tabCoordinator.tabs = pendingTabs.map { item -> TabCoordinator.TabData in
            if let tab = existing[item.id] {
                return tab
            }

            let tab: TabCoordinator.TabData = (item, NavigationCoordinator(), TabCoordinator.TabItemSelectedPublisher())
            Self.prepare(tab, presenter: presenter)
            return tab
        }
    }

    /// This session's profile is the locked one.
    private var isProfileLocked: Bool {
        guard let userSession, let profileLock else { return false }

        return profileLock.profileID == userSession.user.id
    }

    /// The sidebar's selection. While this profile is locked, choosing the profile tab doesn't leave the page
    /// on screen: the unlock prompt opens over it, and only the right PIN goes on to Who's Watching. Cancel
    /// or a wait stays where it was (owner, 13 Nov, NER-935).
    private var tabSelection: Binding<String?> {
        Binding {
            tabCoordinator.selectedTabID
        } set: { newID in
            guard newID == TabItem.starkfinProfileID,
                  newID != tabCoordinator.selectedTabID,
                  let userSession,
                  StarkfinProfileLockStore.activeLock()?.profileID == userSession.user.id
            else {
                tabCoordinator.selectedTabID = newID
                return
            }

            unlockThenShowProfiles()
        }
    }

    private func unlockThenShowProfiles() {
        guard !isUnlocking else { return }

        isUnlocking = true

        Task { @MainActor in
            defer { isUnlocking = false }

            do {
                try await StarkfinProfileLockPrompt.verify(authenticationAction: authenticationAction)

                StarkfinProfileLockStore.end()
                UIDevice.feedback(.success)
                tabCoordinator.selectedTabID = TabItem.starkfinProfileID
            } catch is CancellationError {
                return
            } catch {
                unlockError = error
            }
        }
    }

    /// The profile tab shows the user's avatar once it loads; every other tab its SF Symbol.
    private func icon(for item: TabItem) -> Image {
        if item.id == TabItem.starkfinProfileID, let profileAvatar {
            return Image(uiImage: profileAvatar)
        }

        return Image(systemName: item.systemImage)
    }

    /// Requests starts at its root when it's chosen coming from another tab: a library or request page left
    /// open there looked like the wrong page (NER-904). Other tabs keep their pages.
    private func resetRequestsIfEntered(from oldID: String?, to newID: String?) {
        guard newID == TabItem.starkfinRequestsID, oldID != newID,
              let tab = tabCoordinator.tabs.first(where: { $0.item.id == TabItem.starkfinRequestsID }),
              tab.coordinator.path.isNotEmpty
        else { return }

        userSessionManager.logger.info("Requests tab: clearing \(tab.coordinator.path.count) page(s)")
        tab.coordinator.path.removeAll()
    }

    private func tabRoot(_ tab: TabCoordinator.TabData) -> some View {
        NavigationInjectionView(coordinator: tab.coordinator) {
            tab.item.content
        }
        .environmentObject(tabCoordinator)
        .environment(\.tabItemSelected, tab.publisher)
        .onReceive(tab.publisher) { event in
            // Choosing the current tab again in the sidebar, from a pushed page, returns to its root.
            if !event.isRoot, event.isRepeat {
                tab.coordinator.path.removeAll()
            }
        }
    }

    /// Presents the player from `presenter`, the one place the tabs present it, so there's only ever one
    /// and Stop or Back lands on the page underneath. Whatever `presenter` shows (an earlier player, whose
    /// session `MediaPlayerManager.play` has already stopped, a sheet or a Settings page) is dismissed
    /// first, and the player follows once that has finished (`presentPending`): presenting from the
    /// old player's own coordinator would stack the new one on top of it.
    private func presentPlayer(_ route: NavigationRoute) {
        // Leaving Settings for the player ends the PIN grace (owner, 16 Nov).
        StarkfinPinGrace.endAll()

        // The latest request wins over a page still waiting for an earlier player to go.
        pendingPage = nil

        guard presenter.presentedFullScreen != nil || presenter.presentedSheet != nil else {
            pendingPlayer = nil
            presenter.push(route)
            return
        }

        pendingPlayer = route
        presenter.presentedFullScreen = nil
        presenter.presentedSheet = nil
    }

    /// A `play` link that can't be played lands on the item's page. During playback the page replaces the
    /// player, as a link that plays would (owner's choice, review N8): the player stops and its cover goes,
    /// then the page opens (`presentPending`). With no player up it opens as any other route.
    private func showReplacingPlayer(_ route: NavigationRoute) {
        guard presenter.presentedFullScreen != nil else {
            self.route(route)
            return
        }

        pendingPlayer = nil
        pendingPage = route
        userSessionManager.mediaPlayerManager.currentSession?.stop()
        presenter.presentedFullScreen = nil
    }

    /// Runs when what `presenter` showed has dismissed: the player or page waiting for it follows.
    private func presentPending() {
        guard presenter.presentedFullScreen == nil, presenter.presentedSheet == nil else { return }

        if let pendingPlayer {
            self.pendingPlayer = nil
            presenter.push(pendingPlayer)
        } else if let pendingPage {
            self.pendingPage = nil
            route(pendingPage)
        }
    }

    private var isCurrentSession: Bool {
        userSession === userSessionManager.currentSession
    }

    /// The player is the only full-screen route remote control and links send (`PlayMediaAction`), so it's
    /// told apart by its style rather than by a copy of upstream's route id, which could drift (review N6).
    private func route(_ route: NavigationRoute) {
        if case .fullscreen = route.transitionStyle {
            presentPlayer(route)
        } else {
            // A page sent over Settings (an item from the remote, a link) leaves Settings as far as the PIN grace
            // goes, so it ends, as when the player is sent (owner, 16 Nov; fix round 1, M2).
            StarkfinPinGrace.endAll()
            Task { @MainActor in
                await tabCoordinator.route(to: route)
            }
        }
    }

    private func sidebarTabContent(_ tab: TabCoordinator.TabData) -> some View {
        GeometryReader { proxy in
            tabRoot(tab)
                .environment(\.tabSafeAreaInsets, proxy.safeAreaInsets)
        }
    }

    private func sidebarTabLabel(_ tab: TabCoordinator.TabData) -> some View {
        Label {
            if tab.item.id == TabItem.starkfinProfileID, isProfileLocked {
                // The sidebar keeps only a title's characters: an `Image` in the `Text` is dropped, and SF Symbols'
                // own characters show as boxes. So the lock is U+1F512, which tvOS draws as the colour emoji (NER-935).
                Text(verbatim: "\(tab.item.displayTitle) \u{1F512}")
            } else {
                Text(tab.item.displayTitle)
            }
        } icon: {
            icon(for: tab.item)
        }
        .symbolRenderingMode(.monochrome)
    }

    var body: some View {
        TabView(selection: tabSelection) {
            // The Starkfin mark and name head the main section (tvOS 18+); the profile sits in its own
            // section at the bottom, as on the Samsung.
            TabSection {
                ForEach(tabCoordinator.tabs.filter { $0.item.id != TabItem.starkfinProfileID }, id: \.item.id) { tab in
                    Tab(value: tab.item.id, role: tab.item.id == TabItem.search.id ? .search : nil) {
                        sidebarTabContent(tab)
                    } label: {
                        sidebarTabLabel(tab)
                    }
                }
            } header: {
                // tvOS 26 headings take only text and an icon drawn at the image's own size, so the mark,
                // the wordmark and the gap above Home are one image (Assets: StarkfinSidebarHeaderTV26, padded to
                // match the tvOS 27 header: 16 pt above the mark, 57 below).
                if #available(tvOS 27, *) {
                    // tvOS 27 squeezes a heading's icon into a square; it gets the sidebar header instead (below).
                    EmptyView()
                } else {
                    Label {
                        Text(verbatim: " ")
                    } icon: {
                        Image("StarkfinSidebarHeaderTV26")
                    }
                    .accessibilityLabel(Text(verbatim: "Starkfin"))
                }
            }
            TabSection {
                ForEach(tabCoordinator.tabs.filter { $0.item.id == TabItem.starkfinProfileID }, id: \.item.id) { tab in
                    Tab(value: tab.item.id) {
                        sidebarTabContent(tab)
                    } label: {
                        sidebarTabLabel(tab)
                    }
                }
            } header: {
                // A thin line over the profile, drawn as the heading's icon (Assets: StarkfinSidebarDivider).
                if #available(tvOS 27, *) {
                    // tvOS 27 squeezes heading images and drops drawn shapes, so the line is text (one row).
                    Text(verbatim: String(repeating: "\u{2500}", count: 12))
                        .lineLimit(1)
                        .accessibilityHidden(true)
                } else {
                    Label {
                        Text(verbatim: " ")
                    } icon: {
                        Image("StarkfinSidebarDivider")
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .errorMessage($unlockError)
        .modifier(StarkfinSidebarHeader())
        .environment(\.starkfinFocusBorder, true)
        // Read by Search's "Not in your library" row, which hides Seerr titles over the profile's
        // Max parental rating in Jellyfin (NER-879).
        .environment(\.starkfinSeerr, seerr)
        .environment(\.starkfinSeerrAgeLimit, userSession?.user.data.policy?.maxParentalRating)
        .environmentObject(tabCoordinator)
        // Focus stays on the page underneath a cover presented from here, so on the Apple TV a touch-surface
        // tap during playback pressed the detail page's Play again (a second player, the first left playing
        // with nothing on screen). Applied inside the covers, so their content stays enabled.
        .disabled(isPresenting)
        // Libraries loaded after a failed first try, Seerr found on a later activation, or the first favourite
        // added or the last one removed (NER-1003).
        .onChange(of: tabsKey) {
            pendingTabs = Self.makeTabItems(
                libraries: libraries,
                userSession: userSession,
                profileType: profileType,
                seerr: seerr,
                hasFavorites: favorites.hasFavorites
            )
            applyPendingTabs()
        }
        // Whether the profile has a favourite: once at the start, then on each return from the background (server
        // change messages sent while the TV slept are lost). Hearts toggled meanwhile reload it themselves.
        .onFirstAppear {
            favorites.refresh()
        }
        .onSceneWillEnterForeground {
            favorites.refresh()
        }
        // A tab that must go waits until it's neither selected nor pushed into; leaving it is a selection
        // change, and its Back to root happens while it's selected, so these two cover every quiet moment.
        .onChange(of: isPresenting) {
            applyPendingTabs()
        }
        .onChange(of: tabCoordinator.selectedTabID) { oldID, newID in
            resetRequestsIfEntered(from: oldID, to: newID)
            applyPendingTabs()
            // PIN prompts are Settings prompts only while Settings shows; leaving it (Home, Who's Watching, any
            // other tab) ends the PIN grace (owner, 16 Nov).
            StarkfinPinGrace.setSettingsOpen(newID == TabItem.settings.id)
        }
        // As `NavigationInjectionView` presents them on tvOS.
        .fullScreenCover(item: $presenter.presentedSheet) {
            presenter.presentedSheet = nil
            presentPending()
        } content: { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route.destination
            }
            .environment(\.tabSafeAreaInsets, .zero)
            // The Starkfin gradient, not upstream's `.regularMaterial`: no blur on the A10X (NER-868 L5).
            .starkfinBackground()
        }
        .fullScreenCover(item: $presenter.presentedFullScreen, onDismiss: presentPending) { presentedRoute in
            NavigationInjectionView(coordinator: presentedRoute.coordinator) {
                presentedRoute.route.destination
            }
            .environment(\.tabSafeAreaInsets, .zero)
        }
        .onChange(of: userSessionManager.pendingDeepLink, initial: true) {
            // The previous profile's view, still here while a link signs another session in, leaves the
            // link to the new one: its session is stopped, so nothing it asks for would load.
            guard isCurrentSession, let deepLink = userSessionManager.consumePendingDeepLink() else { return }

            // Only the profile the link names plays it (review S2).
            guard PendingDeepLink.belongs(
                linkServerID: deepLink.serverID,
                linkUserID: deepLink.userID,
                toServerID: userSession?.server.id,
                userID: userSession?.user.id
            ) else {
                userSessionManager.logger.warning("Dropped a deep link for another profile")
                return
            }

            if case let .play(id) = deepLink.destination, let userSession {
                userSessionManager.starkfinPlay(itemID: id, userSession: userSession, fallback: showReplacingPlayer)
            } else {
                route(deepLink.route())
            }
        }
        // Remote control (`PlayNow`, `DisplayContent`) and `play` links.
        .onReceive(userSessionManager.routePublisher) { route in
            guard isCurrentSession else { return }

            self.route(route)
        }
        .task(id: builtInAvatarID) {
            guard let userSession else { return }

            // A round, full-colour bitmap: the sidebar would otherwise tint it like a symbol.
            profileAvatar = await StarkfinAvatarLoader.sidebarImage(
                user: userSession.user,
                server: userSession.server,
                size: Self.profileAvatarSize,
                scale: displayScale
            )?
                .withRenderingMode(.alwaysOriginal)
        }
    }
}

/// tvOS 27's own sidebar header slot, holding the mark-and-wordmark image (its bottom edge carries the gap above Home).
private struct StarkfinSidebarHeader: ViewModifier {

    func body(content: Content) -> some View {
        if #available(tvOS 27, *) {
            content.tabViewSidebarHeader {
                Image("StarkfinSidebarHeader")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    // The image's own size (as tvOS 26 draws it); tvOS 27 would shrink it to fit.
                    .frame(width: 158, height: 90)
                    .accessibilityLabel(Text(verbatim: "Starkfin"))
                    // In from the edges like the tvOS 26 heading, left-aligned like the menu items, and pulled down
                    // onto Home: tvOS leaves room under the header.
                    .padding(.leading, 12)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, -52)
            }
        } else {
            content
        }
    }
}
