//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Coordinators/Tabs/MainTabView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh
// Mirrors Swiftfin tvOS/Starkfin/Shell/StarkfinTabView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import FactoryKit
import SwiftUI

/// The signed-in tabs on iOS (part 2 spec §1, W3): Home, Search and Libraries, a tab bar on iPhone and a sidebar on
/// iPad (`.sidebarAdaptable`), and Requests once Seerr is on for the user (part 3). The profile icon stays at Home's top
/// right and opens Settings, one place left of the TV button (part 4 C4), which the tab roots and the detail pages
/// carry. The tabs own the profile's TV companion (`StarkfinCompanionStore`, `StarkfinCompanionHost`).
/// Links and remote control route as upstream's `MainTabView` does on iOS, which this replaces.
struct StarkfinTabView: View {

    static let librariesTabID = "starkfin-libraries"

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    /// The session these tabs were made for. The previous profile's tabs, still here while a link signs another
    /// session in, leave its link to the new profile's (part 1, final fix round B6).
    @State
    private var session = Container.shared.currentUserSession()

    /// Home, Search and the Libraries list. The library tabs aren't in here: on iOS `TabCoordinator.tabs` can't
    /// change after it's made (only the Apple TV's can), and the libraries can arrive after the tabs.
    @StateObject
    private var tabCoordinator = TabCoordinator {
        StarkfinTabView.homeTab()
        TabItem.search
        StarkfinTabView.librariesTab()
    }

    @StateObject
    private var libraryTabStore = StarkfinLibraryTabStore()

    /// Requests, held outside `tabCoordinator` like the library tabs: the Seerr check can answer after the tabs show
    /// (part 3 spec §1).
    @StateObject
    private var requestsTabStore = StarkfinRequestsTabStore()

    /// The profile's TV companion (part 4): these tabs are made once per profile (`UserSessionRootView`'s `.id`).
    @State
    private var companion = StarkfinCompanionStore(userSession: Container.shared.currentUserSession())

    /// The libraries for the iPad sidebar's Libraries section (spec §1). Empty until the list loads, and on iPhone.
    private let libraries: [StarkfinLibrary]
    /// Seerr for this user, or `nil` while requests aren't available (`StarkfinSignedInRoot`).
    private let seerr: SeerrConnection?

    init(libraries: [StarkfinLibrary], seerr: SeerrConnection?) {
        self.libraries = libraries
        self.seerr = seerr
    }

    @MainActor
    private static func homeTab() -> TabItem {
        let provider = StarkfinHomeProvider()

        return TabItem(id: provider.id, title: provider.displayTitle, systemImage: "house.fill") {
            // No title over the hero (owner 18 Nov): only the status bar and the profile button sit on the picture.
            StarkfinGroupPage(provider: provider, hidesTitle: true)
                // As on the Apple TV, episode cards are named by their show; on iOS a row's title opens its list.
                    .environment(\.starkfinEpisodeCardLabels, true)
                    .environment(\.starkfinRowTitlesOpenLists, true)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            StarkfinSettingsBarButton()
                        }
                        .starkfinOwnBackground()

                        // The TV button is always the trailing item; the profile icon sits one place to its left (C4).
                        ToolbarItem(placement: .topBarTrailing) {
                            StarkfinTVButton()
                        }
                        .starkfinOwnBackground()
                    }
        }
    }

    @MainActor
    private static func librariesTab() -> TabItem {
        TabItem(id: librariesTabID, title: L10n.libraries, systemImage: "rectangle.stack.fill") {
            StarkfinLibrariesView()
        }
    }

    /// The Libraries section is for the iPad's sidebar, which only a regular width has. The compact tab bar (iPhone,
    /// and iPad Split View) shows a section's tabs whatever their tab bar visibility, so there it's left out and the
    /// Libraries tab lists the libraries.
    private var showsLibrarySection: Bool {
        UIDevice.isPad && horizontalSizeClass == .regular && libraries.isNotEmpty
    }

    /// One tab per library, each keeping its place while the list changes.
    private var libraryTabs: [TabCoordinator.TabData] {
        libraryTabStore.tabs(for: libraries)
    }

    /// The Requests tab, once Seerr is on. Discover rows for Full profiles only (`SeerrDiscoverRules.showsRows`).
    private var requestsTab: TabCoordinator.TabData? {
        seerr.map { seerr in
            requestsTabStore.tab(
                for: seerr,
                showsDiscover: SeerrDiscoverRules.showsRows(for: session?.user.starkfinProfileType ?? .restricted)
            )
        }
    }

    /// A tab held outside `tabCoordinator`: a library, or Requests.
    private func ownTab(id: String?) -> TabCoordinator.TabData? {
        libraryTabStore.tab(id: id) ?? requestsTabStore.tab(id: id)
    }

    /// Home, Search and, without the section, the Libraries list.
    private var mainTabs: [TabCoordinator.TabData] {
        tabCoordinator.tabs.filter { tab in
            !(showsLibrarySection && tab.item.id == Self.librariesTabID)
        }
    }

    /// The section's tabs: the Libraries list first, then each library. iPadOS shows the section in the top tab bar
    /// (sidebar collapsed) as one "Libraries" item that opens its first tab, so the list goes first: it's in the
    /// top tab bar and not the sidebar, and each library the other way round.
    private var sectionTabs: [TabCoordinator.TabData] {
        tabCoordinator.tabs.filter { $0.item.id == Self.librariesTabID } + libraryTabs
    }

    /// The selected tab. `TabCoordinator` tells only its own tabs they were chosen (a second tap scrolls a root page
    /// to the top), so a library tab or Requests is told here.
    private var selection: Binding<String?> {
        Binding {
            tabCoordinator.selectedTabID
        } set: { newID in
            let oldID = tabCoordinator.selectedTabID
            tabCoordinator.selectedTabID = newID

            if let tab = ownTab(id: newID) {
                tab.publisher.send(.init(isRoot: tab.coordinator.path.isEmpty, isRepeat: oldID == newID))
            }
        }
    }

    /// Opens a link or remote control's page in the selected tab, as `TabCoordinator.route` does for its own tabs.
    private func route(to route: NavigationRoute) async {
        if let tab = ownTab(id: tabCoordinator.selectedTabID) {
            tab.coordinator.push(route)
        } else {
            await tabCoordinator.route(to: route)
        }
    }

    /// Routes the waiting link, once (taking it clears it), as upstream's iOS tabs do.
    private func takePendingDeepLink() {
        guard session === userSessionManager.currentSession,
              let deepLink = userSessionManager.consumePendingDeepLink()
        else { return }

        Task { @MainActor in
            await route(to: deepLink.route())
        }
    }

    /// Search, the Libraries list and Requests get the TV button here (part 4 C4, plan ruling P9). Home has its own
    /// beside the profile icon, and a library page draws its own, as it's also pushed from the Libraries list.
    private static func rootShowsTVButton(_ tabID: String) -> Bool {
        [TabItem.search.id, librariesTabID, TabItem.starkfinRequestsID].contains(tabID)
    }

    private func tabRoot(_ tab: TabCoordinator.TabData) -> some View {
        NavigationInjectionView(coordinator: tab.coordinator) {
            if Self.rootShowsTVButton(tab.item.id) {
                tab.item
                    .content
                    .starkfinTVButton()
            } else {
                tab.item.content
            }
        }
        .environmentObject(tabCoordinator)
        .environment(\.tabItemSelected, tab.publisher)
        // Above the navigation bar: the heroes' top space (the status bar and the Dynamic Island).
        .starkfinProvidesStatusBarInset()
    }

    private func tabLabel(_ tab: TabCoordinator.TabData) -> some View {
        Label(tab.item.displayTitle, systemImage: tab.item.systemImage)
    }

    private func requestsTabContent(_ tab: TabCoordinator.TabData) -> some TabContent<String?> {
        Tab(value: tab.item.id) {
            tabRoot(tab)
        } label: {
            tabLabel(tab)
        }
    }

    var body: some View {
        TabView(selection: selection) {
            // No `.search` role for Search, unlike upstream (NER-990): with it, an iPhone moves the search field into
            // the tab bar whatever `SearchView` asks for, and iOS 27 hides it until tapped. As a plain tab, the field
            // shows at the top of the page, on iPhone and iPad.
            ForEach(mainTabs, id: \.item.id) { tab in
                Tab(value: tab.item.id) {
                    tabRoot(tab)
                } label: {
                    tabLabel(tab)
                }
            }

            if showsLibrarySection {
                TabSection(L10n.libraries) {
                    ForEach(sectionTabs, id: \.item.id) { tab in
                        let isList = tab.item.id == Self.librariesTabID

                        Tab(value: tab.item.id) {
                            tabRoot(tab)
                        } label: {
                            tabLabel(tab)
                        }
                        // The list in the top tab bar only, each library in the sidebar only. On each tab, not the
                        // section: on the section it hides the whole section from the top tab bar.
                        .defaultVisibility(isList ? .hidden : .automatic, for: .sidebar)
                        .defaultVisibility(isList ? .automatic : .hidden, for: .tabBar)
                    }
                }
            }

            // Requests: the fourth item on iPhone, below the libraries on iPad (part 3 spec §1), as on the Apple TV,
            // where it follows the libraries as an item of its own (owner 20 Nov). It joins when the Seerr check
            // answers, without taking the selection.
            if let requestsTab {
                if showsLibrarySection {
                    // iPadOS lists loose tabs above the sections, so beside the Libraries section Requests needs a
                    // section of its own. Its title is the top tab bar's name for it (sidebar collapsed); an untitled
                    // section left a blank item there and a blank header in the sidebar.
                    TabSection(requestsTab.item.displayTitle) {
                        requestsTabContent(requestsTab)
                    }
                } else {
                    requestsTabContent(requestsTab)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // The "Playing on" bar, on the `TabView` itself (part 4 spec §2).
        .modifier(StarkfinPlayingOnAccessory(companion: companion))
        // As on the Apple TV: Search's "Not in your library" row, the detail pages and Requests read these.
        .environment(\.starkfinSeerr, seerr)
        .environment(\.starkfinSeerrAgeLimit, session?.user.data.policy?.maxParentalRating)
        // A library chosen in the sidebar, when the width turns compact: its tab leaves, so show the Libraries list.
        .onChange(of: showsLibrarySection) { _, showsLibrarySection in
            if !showsLibrarySection, libraryTabStore.tab(id: tabCoordinator.selectedTabID) != nil {
                tabCoordinator.selectedTabID = Self.librariesTabID
            }
        }
        .onChange(of: userSessionManager.pendingDeepLink) {
            takePendingDeepLink()
        }
        // A link that switched profile is set before the new profile's tabs appear.
        .onAppear {
            takePendingDeepLink()
        }
        // Remote control (`PlayNow`, `DisplayContent`).
        .onReceive(userSessionManager.routePublisher) { route in
            Task { @MainActor in
                await self.route(to: route)
            }
        }
        // The TV companion: Play's switch, the TV button, its sheets and the session reads (part 4).
        .starkfinCompanionHost(companion)
    }
}

/// The library tabs' navigation, made the first time each library shows and then kept. A list that arrives after the
/// tabs (iPad, `StarkfinSignedInRoot`) adds its tabs to the sidebar without rebuilding the others, so no page the user
/// has opened is lost (the Apple TV's `StarkfinTabView` replaces its tabs in place for the same reason).
@MainActor
private final class StarkfinLibraryTabStore: ObservableObject {

    private var tabsByID: [String: TabCoordinator.TabData] = [:]

    func tabs(for libraries: [StarkfinLibrary]) -> [TabCoordinator.TabData] {
        libraries.map { library in
            let item = library.tabItem

            if let tab = tabsByID[item.id] {
                return tab
            }

            let tab: TabCoordinator.TabData = (item, NavigationCoordinator(), TabCoordinator.TabItemSelectedPublisher())
            tabsByID[item.id] = tab
            return tab
        }
    }

    func tab(id: String?) -> TabCoordinator.TabData? {
        id.flatMap { tabsByID[$0] }
    }
}

/// The Requests tab's navigation, made once Seerr is on and then kept: a session's check never turns it off again
/// (`StarkfinSignedInRoot`).
@MainActor
private final class StarkfinRequestsTabStore: ObservableObject {

    private var tab: TabCoordinator.TabData?

    func tab(for seerr: SeerrConnection, showsDiscover: Bool) -> TabCoordinator.TabData {
        if let tab {
            return tab
        }

        let tab: TabCoordinator.TabData = (
            TabItem.starkfinRequests(seerr: seerr, showsDiscover: showsDiscover),
            NavigationCoordinator(),
            TabCoordinator.TabItemSelectedPublisher()
        )
        self.tab = tab
        return tab
    }

    func tab(id: String?) -> TabCoordinator.TabData? {
        tab.flatMap { $0.item.id == id ? $0 : nil }
    }
}

/// The profile icon at the top right of Home's root (spec W3), as upstream's first tab has it: it opens Settings. It
/// floats over the hero's picture, so it sits on its own dark circle rather than iOS 26's clear glass, which took on
/// the picture's colours (owner 18 Nov). It shows the profile's chosen avatar, as its Who's Watching tile does
/// (NER-992; upstream's button showed only the Jellyfin picture).
private struct StarkfinSettingsBarButton: View {

    /// The avatar inside the circle; with the padding, about the size of upstream's button.
    private static let avatarSize: CGFloat = 28

    @Injected(\.currentUserSession)
    private var userSession

    @Router
    private var router

    var body: some View {
        if router.isRootOfPath, let userSession {
            Button {
                router.route(to: .settings)
            } label: {
                StarkfinOpenProfileAvatar(user: userSession.user, server: userSession.server, size: Self.avatarSize)
            }
            .accessibilityLabel(L10n.settings)
            .padding(4)
            .background {
                Circle()
                    .fill(StarkfinTheme.backgroundBottom.opacity(0.8))
                    .overlay {
                        Circle()
                            .strokeBorder(StarkfinTheme.border, lineWidth: 1)
                    }
            }
        }
    }
}

extension ToolbarContent {

    /// Takes iOS 26's shared glass off a toolbar item that draws its own background.
    @ToolbarContentBuilder
    func starkfinOwnBackground() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
