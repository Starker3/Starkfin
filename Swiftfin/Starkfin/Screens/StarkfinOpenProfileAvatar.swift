//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// The open profile's avatar on the profile button and at the top of Settings, drawn as its Who's Watching tile draws
/// it (NER-992): the built-in avatar chosen for it, a household profile's picture in Homestead or its initial
/// (NER-1082), else its Jellyfin picture. It follows My profile's choice as it changes.
struct StarkfinOpenProfileAvatar: View {

    @StoredValue
    private var builtInAvatarID: String

    let user: UserState
    let server: ServerState
    let size: CGFloat

    init(user: UserState, server: ServerState, size: CGFloat) {
        self.user = user
        self.server = server
        self.size = size
        _builtInAvatarID = StoredValue(.User.starkfinAvatar(id: user.id))
    }

    private var householdTile: HouseholdTile? {
        guard user.starkfinIsHouseholdProfile else { return nil }

        return StarkfinHouseholdStore.tile(forProfileID: user.id, serverID: user.serverID)
    }

    var body: some View {
        let householdTile = householdTile

        switch OpenProfileAvatarRules.source(
            builtInAvatarID: builtInAvatarID,
            householdName: householdTile?.name,
            householdPicture: householdTile.flatMap { tile in
                HouseholdAvatarRules.pictureURL(profileImage: tile.profileImage, serverURL: server.effectiveServerURL)
            }
        ) {
        case let .builtIn(avatar):
            StarkfinBuiltInAvatarView(avatar: avatar, size: size)

        case let .householdPicture(url, initial):
            StarkfinHouseholdArtwork(
                source: .picture(url, initial: initial),
                background: HouseholdAvatarRules.pictureBackground(householdTile?.pictureBackground),
                size: size
            )

        case let .initial(initial):
            ZStack {
                Circle()
                    .fill(StarkfinTheme.surface)

                Text(verbatim: initial)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(StarkfinTheme.text)
            }
            .frame(width: size, height: size)

        case .picture:
            StarkfinAvatar(user: user, server: server, size: size)
        }
    }
}

/// The profile row at the top of a Full profile's Settings: upstream's `UserProfileRow` with the open profile's
/// avatar in place of its Jellyfin picture (NER-992).
struct StarkfinOpenProfileRow: View {

    let user: UserState
    let server: ServerState
    let name: String
    var action: (() -> Void)?

    var body: some View {
        Button {
            action?()
        } label: {
            HStack {
                StarkfinOpenProfileAvatar(user: user, server: server, size: 50)
                    .accessibilityHidden(true)

                Text(name)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.body)
                        .fontWeight(.regular)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.primary, .secondary)
    }
}
