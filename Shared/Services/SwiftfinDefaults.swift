//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import Foundation
import SwiftUI
import UIKit

// TODO: organize
// TODO: all user settings could be moved to `StoredValues`?

// Note: Only use Defaults for basic single-value settings.
//       For larger data types and collections, use `StoredValue` instead.

// MARK: Suites

extension UserDefaults {

    // MARK: App

    /// Settings that should apply to the app
    static let appSuite = UserDefaults(suiteName: "swiftfinApp")!

    // MARK: User

    static var currentUserSuite: UserDefaults {
        switch Defaults[.lastSignedInUserID] {
        case .signedOut:
            userSuite(id: "default")
        case let .signedIn(userID):
            userSuite(id: userID)
        }
    }

    static func userSuite(id: String) -> UserDefaults {
        UserDefaults(suiteName: id)!
    }

    #if os(tvOS)
    /// Starkfin: the settings a Full profile chooses for every profile on this TV (NER-847). Restricted
    /// profiles can't open those settings, so per-profile copies left them on the defaults.
    static let starkfinDeviceSettings = UserDefaults(suiteName: "starkfinDeviceSettings")!
    #elseif os(iOS)
    /// Starkfin for iOS: as on tvOS (`StarkfinDeviceSettings`, plan ruling R5).
    static let starkfinDeviceSettings = UserDefaults(suiteName: "starkfinDeviceSettings")!
    #endif
}

private extension Defaults.Keys {

    static func AppKey<Value: Defaults.Serializable>(_ name: String) -> Key<Value?> {
        Key(name, suite: .appSuite)
    }

    static func AppKey<Value: Defaults.Serializable>(_ name: String, default: Value) -> Key<Value> {
        Key(name, default: `default`, suite: .appSuite)
    }

    static func UserKey<Value: Defaults.Serializable>(_ name: String, default: Value) -> Key<Value> {
        #if os(tvOS)
        // Starkfin: every one of these is set in Settings, which only Full profiles see, so on this TV they
        // apply to every profile (NER-847).
        Key(name, default: `default`, suite: .starkfinDeviceSettings)
        #else
        // Starkfin for iOS: as on tvOS, only Full profiles reach these settings, so they apply to every profile on
        // this device (NER-847, plan ruling R5).
        Key(name, default: `default`, suite: .starkfinDeviceSettings)
        #endif
    }
}

// MARK: App

extension Defaults.Keys {

    /// The _real_ accent color key to be used.
    ///
    /// This is set externally whenever the app or user accent colors change,
    /// depending on the current app state.
    static var accentColor: Key<Color> = AppKey("accentColor", default: .starkfinDefaultAccent)

    /// The _real_ appearance key to be used.
    ///
    /// This is set externally whenever the app or user appearances change,
    /// depending on the current app state.
    static let appearance: Key<AppAppearance> = AppKey("appearance", default: .system)

    /// The appearance default for non-user contexts.
    /// /// Only use for `set`, use `appearance` for `get`.
    static let appAppearance: Key<AppAppearance> = AppKey("appAppearance", default: .system)

    static let backgroundSignOutInterval: Key<TimeInterval> = AppKey("backgroundSignOutInterval", default: 3600)
    static let backgroundTimeStamp: Key<Date> = AppKey("backgroundTimeStamp", default: Date.now)
    static let lastSignedInUserID: Key<UserSessionState> = AppKey("lastSignedInUserID", default: .signedOut)
    static let lastServerInformationRefreshDate: Key<Date> = AppKey("lastServerInformationRefreshDate", default: .distantPast)

    static let selectUserDisplayType: Key<LibraryDisplayType> = AppKey("selectUserDisplayType", default: .grid)
    static let selectUserServerSelection: Key<SelectUserServerSelection> = AppKey("selectUserServerSelection", default: .all)
    static let selectUserSortOrder: Key<SelectUserSortOrder> = AppKey("selectUserSortOrder", default: .name)
    static let selectUserAllServersSplashscreen: Key<SelectUserServerSelection> = AppKey("selectUserAllServersSplashscreen", default: .all)
    static let selectUserUseSplashscreen: Key<Bool> = AppKey("selectUserUseSplashscreen", default: true)

    static let signOutOnBackground: Key<Bool> = AppKey("signOutOnBackground", default: true)
    static let signOutOnClose: Key<Bool> = AppKey("signOutOnClose", default: false)
}

// MARK: User

extension Defaults.Keys {

    /// The accent color default for user contexts.
    /// Only use for `set`, use `accentColor` for `get`.
    static var userAccentColor: Key<Color> {
        #if os(tvOS)
        // Starkfin: each profile keeps its own accent colour, set in its own section of Settings (NER-847).
        Key("userAccentColor", default: .starkfinDefaultAccent, suite: .currentUserSuite)
        #else
        // Starkfin for iOS: each profile keeps its own accent colour, as on tvOS (NER-847).
        Key("userAccentColor", default: .starkfinDefaultAccent, suite: .currentUserSuite)
        #endif
    }

    /// The appearance default for user contexts.
    /// /// Only use for `set`, use `appearance` for `get`.
    static var userAppearance: Key<AppAppearance> {
        UserKey("userAppearance", default: .system)
    }

    enum Customization {

        static var itemViewType: Key<ItemViewType> {
            UserKey("mediaItemViewType", default: .enhanced)
        }

        static var itemBarActionButtons: Key<[ItemActionButton]> {
            UserKey(
                "itemBarActionButtons",
                default: ItemActionButton.defaultBarActionButtons
            )
        }

        static var itemMenuActionButtons: Key<[ItemActionButton]> {
            UserKey(
                "itemMenuActionButtons",
                default: ItemActionButton.defaultMenuActionButtons
            )
        }

        static var nextUpPosterType: Key<PosterDisplayType> {
            UserKey("nextUpPosterType", default: .portrait)
        }

        static var recentlyAddedPosterType: Key<PosterDisplayType> {
            UserKey("recentlyAddedPosterType", default: .portrait)
        }

        static var latestInLibraryPosterType: Key<PosterDisplayType> {
            UserKey("latestInLibraryPosterType", default: .portrait)
        }

        static var shouldShowRecommendations: Key<Bool> {
            UserKey("shouldShowRecommendations", default: true)
        }

        static var shouldShowMissingSeasons: Key<Bool> {
            UserKey("shouldShowMissingSeasons", default: true)
        }

        static var shouldShowMissingEpisodes: Key<Bool> {
            UserKey("shouldShowMissingEpisodes", default: true)
        }

        static var similarPosterType: Key<PosterDisplayType> {
            UserKey("similarPosterType", default: .portrait)
        }

        // TODO: have search poster type by types of items if applicable
        static var searchPosterType: Key<PosterDisplayType> {
            UserKey("searchPosterType", default: .portrait)
        }

        static var tabBarPlacement: Key<TabBarPlacement> {
            UserKey("tabBarPlacement", default: .sidebar)
        }

        enum Poster {

            static var configuration: Key<PosterConfiguration> {
                UserKey("posterConfiguration", default: .default)
            }
        }

        enum Library {

            static var cinematicBackground: Key<Bool> {
                // Starkfin: no live blur on tvOS (A10X). Users can still enable it in Settings.
                #if os(tvOS)
                UserKey("libraryCinematicBackground", default: false)
                #else
                UserKey("libraryCinematicBackground", default: true)
                #endif
            }

            static var enabledDrawerFilters: Key<[ItemFilterType]> {
                UserKey(
                    "libraryEnabledDrawerFilters",
                    default: ItemFilterType.allCases
                )
            }

            static var letterPickerOrientation: Key<LetterPickerOrientation> {
                UserKey("letterPickerOrientation", default: .disabled)
            }

            static var style: Key<LibraryStyle> {
                #if os(iOS)
                // Starkfin for iOS: any profile changes this from the library's menu, so it stays per profile
                // (plan ruling R5a).
                Key(
                    "libraryStyle",
                    default: .init(
                        displayType: .grid,
                        posterDisplayType: .portrait,
                        listColumnCount: 1
                    ),
                    suite: .currentUserSuite
                )
                #else
                UserKey(
                    "libraryStyle",
                    default: .init(
                        displayType: .grid,
                        posterDisplayType: .portrait,
                        listColumnCount: 1
                    )
                )
                #endif
            }

            static var randomImage: Key<Bool> {
                UserKey("libraryRandomImage", default: true)
            }

            static var showFavorites: Key<Bool> {
                UserKey("libraryShowFavorites", default: true)
            }

            static var rememberLayout: Key<Bool> {
                UserKey("libraryRememberLayout", default: false)
            }

            static var rememberSort: Key<Bool> {
                UserKey("libraryRememberSort", default: false)
            }
        }

        enum Home {

            static var showRecentlyAdded: Key<Bool> {
                UserKey("showRecentlyAdded", default: true)
            }

            static var resumeNextUp: Key<Bool> {
                UserKey("homeResumeNextUp", default: false)
            }

            static var maxNextUp: Key<TimeInterval> {
                UserKey(
                    "homeMaxNextUp",
                    default: 366 * 86400
                )
            }

            static var showRecentlyPlayed: Key<Bool> {
                UserKey("showRecentlyPlayed", default: false)
            }
        }

        enum Search {

            static var enabledDrawerFilters: Key<[ItemFilterType]> {
                // Starkfin: no filter chips on tvOS Search (family UI). Admins can turn them back on in Settings.
                #if os(tvOS)
                UserKey("searchEnabledDrawerFilters", default: [])
                #else
                UserKey(
                    "searchEnabledDrawerFilters",
                    default: ItemFilterType.allCases
                )
                #endif
            }
        }
    }

    enum VideoPlayer {

        static var appMaximumBitrate: Key<PlaybackBitrate> {
            UserKey("appMaximumBitrate", default: .max)
        }

        static var appMaximumBitrateTest: Key<PlaybackBitrateTestSize> {
            UserKey("appMaximumBitrateTest", default: .regular)
        }

        static var autoPlayEnabled: Key<Bool> {
            UserKey("autoPlayEnabled", default: true)
        }

        static var barActionButtons: Key<[VideoPlayerActionButton]> {
            UserKey(
                "barActionButtons",
                default: VideoPlayerActionButton.defaultBarActionButtons
            )
        }

        static var jumpBackwardInterval: Key<MediaJumpInterval> {
            UserKey("jumpBackwardLength", default: .fifteen)
        }

        static var jumpForwardInterval: Key<MediaJumpInterval> {
            UserKey("jumpForwardLength", default: .fifteen)
        }

        static var menuActionButtons: Key<[VideoPlayerActionButton]> {
            UserKey(
                "menuActionButtons",
                default: VideoPlayerActionButton.defaultMenuActionButtons
            )
        }

        static var resumeOffset: Key<Int> {
            UserKey("resumeOffset", default: 0)
        }

        static var supplements: Key<[VideoPlayerSupplementType]> {
            UserKey(
                "videoPlayerSupplements",
                default: VideoPlayerSupplementType.supportedCases
            )
        }

        static var mediaPlayerType: Key<MediaPlayerType> {
            UserKey("videoPlayerType", default: .mpv)
        }

        enum Gesture {

            static var horizontalPanAction: Key<PanGestureAction> {
                UserKey("videoPlayerHorizontalPanGesture", default: .none)
            }

            static var horizontalSwipeAction: Key<SwipeGestureAction> {
                UserKey("videoPlayerhorizontalSwipeAction", default: .none)
            }

            static var longPressAction: Key<LongPressGestureAction> {
                UserKey("videoPlayerLongPressGesture", default: .gestureLock)
            }

            static var longPressSpeedMultiplier: Key<PlaybackSpeed> {
                UserKey(
                    "videoPlayerLongPressSpeedMultiplier",
                    default: .two
                )
            }

            static var multiTapGesture: Key<MultiTapGestureAction> {
                UserKey("videoPlayerMultiTapGesture", default: .none)
            }

            static var doubleTouchGesture: Key<DoubleTouchGestureAction> {
                UserKey("videoPlayerDoubleTouchGesture", default: .none)
            }

            static var pinchGesture: Key<PinchGestureAction> {
                UserKey("videoPlayerSwipeGesture", default: .aspectFill)
            }

            static var verticalPanLeftAction: Key<PanGestureAction> {
                UserKey("videoPlayerverticalPanLeftAction", default: .none)
            }

            static var verticalPanRightAction: Key<PanGestureAction> {
                UserKey("videoPlayerverticalPanRightAction", default: .none)
            }
        }

        enum Overlay {

            static var chapterSlider: Key<Bool> {
                UserKey("chapterSlider", default: true)
            }

            // Timestamp
            static var trailingTimestampType: Key<TrailingTimestampType> {
                #if os(iOS)
                // Starkfin for iOS: any profile toggles this in the player, so it stays per profile (plan ruling R5a).
                Key("trailingTimestamp", default: .timeLeft, suite: .currentUserSuite)
                #else
                UserKey("trailingTimestamp", default: .timeLeft)
                #endif
            }
        }

        enum Playback {

            static var appMaximumResolution: Key<PlaybackResolution> {
                UserKey("appMaximumResolution", default: .max)
            }

            static var appMaximumBitrate: Key<PlaybackBitrate> {
                UserKey("appMaximumBitrate", default: .auto)
            }

            static var appMaximumBitrateTest: Key<PlaybackBitrateTestSize> {
                UserKey("appMaximumBitrateTest", default: .regular)
            }

            static var compatibilityMode: Key<PlaybackCompatibility> {
                UserKey("compatibilityMode", default: .auto)
            }

            static var customDeviceProfileAction: Key<CustomDeviceProfileAction> {
                UserKey("customDeviceProfileAction", default: .add)
            }

            static var rates: Key<[Double]> {
                UserKey("videoPlayerPlaybackRates", default: [0.5, 1.0, 1.25, 1.5, 2.0])
            }

            static var playbackRate: Key<Double> {
                #if os(tvOS)
                // Starkfin: each profile keeps its own playback speed, which every profile can change from the
                // player (NER-861).
                Key("playbackRate", default: 1.0, suite: .currentUserSuite)
                #else
                // Starkfin for iOS: per profile, as on tvOS, since `UserKey` is device-wide on iOS now (NER-861).
                Key("playbackRate", default: 1.0, suite: .currentUserSuite)
                #endif
            }
        }

        enum Subtitle {

            static var captionProfileID: Key<String> {
                #if os(iOS)
                // Starkfin for iOS: any profile picks this in the player, so it stays per profile (plan ruling R5a).
                Key("captionProfileID", default: "", suite: .currentUserSuite)
                #else
                UserKey("captionProfileID", default: "")
                #endif
            }
        }

        enum Transition {

            static var automaticPictureInPicture: Key<Bool> {
                UserKey("automaticPictureInPicture", default: false)
            }

            static var pauseOnBackground: Key<Bool> {
                UserKey("playInBackground", default: true)
            }
        }
    }

    // Experimental settings
    enum Experimental {

        // TODO: don't use L10n key as key, just used to not
        // lose translations
        static var downloads: Key<Bool> {
            UserKey(L10n.download, default: false)
        }

        static var serverConnectionAutoSwitch: Key<Bool> {
            UserKey("experimentalServerConnectionAutoSwitch", default: false)
        }

        #if os(iOS)
        static var chromecast: Key<Bool> {
            UserKey("experimentalChromecast", default: false)
        }
        #endif

        static var videoPlayerEPG: Key<Bool> {
            UserKey("experimentalVideoPlayerEPG", default: false)
        }
    }

    // tvos specific

    static var confirmClose: Key<Bool> {
        UserKey("confirmClose", default: false)
    }
}

// MARK: Debug

#if DEBUG

extension UserDefaults {

    static let debugSuite = UserDefaults(suiteName: "swiftfinstore-debug-defaults")!
}

extension Defaults.Keys {

    static func DebugKey<Value: Defaults.Serializable>(_ name: String, default: Value) -> Key<Value> {
        Key(name, default: `default`, suite: .appSuite)
    }

    static let sendProgressReports: Key<Bool> = DebugKey("sendProgressReports", default: true)
}
#endif
