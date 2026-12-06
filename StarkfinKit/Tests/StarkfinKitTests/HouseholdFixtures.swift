//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Homestead responses from staging (Jellyfin 12.4, Homestead 1.7.5.102), in PascalCase as the server sends them,
/// with made-up ids. Main account `1111…`, Kids `2222…` (PIN), Teen `3333…` (no PIN), Tween `4444…` (PIN).
enum HouseholdFixtures {

    static let mainID = "11111111111111111111111111111111"
    static let kidsID = "22222222222222222222222222222222"
    static let teenID = "33333333333333333333333333333333"
    static let tweenID = "44444444444444444444444444444444"
    static let moviesID = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    static let showsID = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

    static let list = Data(#"""
    [
      {"ProfileUserId":"11111111111111111111111111111111","ProfileName":"Family","AvatarInitial":"F","AvatarColor":"#1F77B4","TransparentAvatar":false,"RequiresPin":true,"HasPin":true,"IsMaster":true,"IsAdministrator":false,"LockoutMinutes":5,"MaxSubProfiles":5,"BypassPinOnLocalNetwork":false,"AllowedDeviceIds":[],"IsBonfire":false,"CanOpen":true,"MasterUserId":"11111111111111111111111111111111"},
      {"ProfileUserId":"22222222222222222222222222222222","ProfileName":"Kids","AvatarInitial":"K","AvatarColor":"#1F77B4","TransparentAvatar":false,"RequiresPin":true,"HasPin":true,"IsMaster":false,"LockoutMinutes":5,"EnabledFolders":["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"],"AllLibraries":true,"BlockedTags":[],"AllowedTags":[],"BypassPinOnLocalNetwork":false,"AllowedDeviceIds":[],"IsBonfire":false,"CanOpen":true,"MasterUserId":"11111111111111111111111111111111"},
      {"ProfileUserId":"33333333333333333333333333333333","ProfileName":"Teen","AvatarInitial":"T","AvatarColor":"#1F77B4","TransparentAvatar":false,"RequiresPin":false,"HasPin":false,"IsMaster":false,"LockoutMinutes":5,"EnabledFolders":["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"],"AllLibraries":true,"BlockedTags":[],"AllowedTags":[],"BypassPinOnLocalNetwork":false,"AllowedDeviceIds":[],"IsBonfire":false,"CanOpen":true,"MasterUserId":"11111111111111111111111111111111"},
      {"ProfileUserId":"44444444444444444444444444444444","ProfileName":"Tween","AvatarInitial":"T","AvatarColor":"#1F77B4","TransparentAvatar":false,"RequiresPin":true,"HasPin":true,"IsMaster":false,"LockoutMinutes":5,"EnabledFolders":["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"],"AllLibraries":false,"BlockedTags":[],"AllowedTags":[],"BypassPinOnLocalNetwork":false,"AllowedDeviceIds":[],"IsBonfire":false,"CanOpen":true,"MasterUserId":"11111111111111111111111111111111"}
    ]
    """#.utf8)

    /// The same shape as the API docs show it (camelCase), for the case-insensitive decoder.
    static let listCamelCase = Data(#"""
    [{"profileUserId":"11111111111111111111111111111111","profileName":"Family","avatarColor":"#00A4DC","requiresPin":false,"hasPin":false,"isMaster":true,"canOpen":true,"masterUserId":"11111111111111111111111111111111"}]
    """#.utf8)

    static let ratings = Data(#"""
    {"Country":"NZ","Ratings":[{"Score":0,"Labels":["Exempt","G"]},{"Score":13,"Labels":["RP13","PG"]},{"Score":15,"Labels":["R15"]},{"Score":16,"Labels":["RP16","M"]},{"Score":18,"Labels":["RP18"]}]}
    """#.utf8)

    /// The live server's list (New Zealand, owner 16 Nov) from `/Localization/ParentalRatings`, grouped by score
    /// with every name: Exempt 0/0, G 0/0, 10 10, RP13 13/0, PG 13/0, GY 13/1, R13 13/1, 14 14, R15 15/0,
    /// RP16 16/0, M 16/0, R16 16/1, RP18 18/0, R18 18/1, GA 18/1. MA (1000), Objectionable and R (1001) and the
    /// unscored "Unrated" are left out, as Homestead leaves them out. PG sits at 13 and there's no PG-13.
    static let liveRatings = Data(#"""
    {"Country":"NZ","Ratings":[{"Score":0,"Labels":["Exempt","G"]},{"Score":10,"Labels":["10"]},{"Score":13,"Labels":["RP13","PG","GY","R13"]},{"Score":14,"Labels":["14"]},{"Score":15,"Labels":["R15"]},{"Score":16,"Labels":["RP16","M","R16"]},{"Score":18,"Labels":["RP18","R18","GA"]}]}
    """#.utf8)

    static let libraries = Data(#"""
    [{"Id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","Name":"Movies","CollectionType":"movies"},{"Id":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","Name":"Shows","CollectionType":"tvshows"}]
    """#.utf8)

    static let switchResult = Data(#"""
    {"ActiveProfileToken":"0123456789abcdef0123456789abcdef","JellyfinUserId":"22222222222222222222222222222222","LibraryArtwork":[]}
    """#.utf8)

    static let createResult = Data(#"""
    {"ProfileUserId":"55555555555555555555555555555555","ProfileName":"QA Test"}
    """#.utf8)
}
