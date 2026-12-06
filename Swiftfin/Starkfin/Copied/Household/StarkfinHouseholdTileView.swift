//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Household/StarkfinHouseholdTileView.swift at 0ddb08d0. Keep in step:
// Scripts/Starkfin/check-ios-copies.sh

import StarkfinKit
import SwiftUI

/// A household profile's round artwork on Who's Watching (spec 4): the built-in avatar chosen for it on this device,
/// else its picture in Homestead, else its initial (NER-1082). A lock badge shows when it needs a PIN. It's dimmed
/// while its main account must sign in again. It needs no stored profile, so profiles show before they've been
/// opened on this TV.
struct StarkfinHouseholdAvatar: View {

    @StoredValue
    private var builtInAvatarID: String

    let tile: HouseholdTile
    let size: CGFloat

    init(tile: HouseholdTile, size: CGFloat) {
        self.tile = tile
        self.size = size
        _builtInAvatarID = StoredValue(.User.starkfinAvatar(id: tile.profileID))
    }

    private var source: HouseholdAvatarSource {
        HouseholdAvatarRules.source(
            builtInAvatarID: builtInAvatarID,
            profileImage: tile.profileImage,
            // Only looked up for a profile with a picture.
            serverURL: tile.profileImage == nil ? nil : StarkfinHouseholdArtwork.serverURL(mainID: tile.mainID),
            name: tile.name
        )
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            StarkfinHouseholdArtwork(
                source: source,
                background: HouseholdAvatarRules.pictureBackground(tile.pictureBackground),
                size: size
            )

            if tile.needsPin {
                StarkfinLockBadge(size: size)
            }
        }
        .frame(width: size, height: size)
        .opacity(tile.isAvailable ? 1 : 0.45)
    }
}

/// A household profile's built-in avatar, picture or initial, round, without the lock badge or dimming (NER-1082).
/// The picture loads as `StarkfinAvatar`'s does (decoded at display size, cropped, round, from the `local` pipeline,
/// so it also shows offline once seen), with the initial until it loads or if it can't: a 404 is not retried.
struct StarkfinHouseholdArtwork: View {

    private struct Loaded {
        let url: URL
        let image: UIImage
    }

    @State
    private var loaded: Loaded?

    let source: HouseholdAvatarSource
    /// Homestead's colour behind the picture (0xRRGGBB), `nil` for the tile's surface.
    let background: UInt32?
    let size: CGFloat

    /// The household's server address: the main account's server.
    static func serverURL(mainID: String) -> URL? {
        StarkfinProfileStore.users
            .first { HouseholdRules.sameID($0.id, mainID) }
            .flatMap(StarkfinHouseholdStore.server(for:))?
            .effectiveServerURL
    }

    var body: some View {
        switch source {
        case let .builtIn(avatar):
            StarkfinBuiltInAvatarView(avatar: avatar, size: size)

        case let .picture(url, initial):
            picture(url: url, initial: initial)

        case let .initial(initial):
            initialView(initial)
        }
    }

    private func picture(url: URL, initial: String) -> some View {
        let image = loaded.flatMap { $0.url == url ? $0.image : nil }

        return ZStack {
            if let image {
                Circle()
                    .fill(background.map { Color(starkfinRGB: $0) } ?? StarkfinTheme.surface)

                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                initialView(initial)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            guard let image = await StarkfinAvatarLoader.image(url: url, size: size, circular: true) else { return }

            loaded = Loaded(url: url, image: image)
        }
    }

    private func initialView(_ initial: String) -> some View {
        ZStack {
            Circle()
                .fill(StarkfinTheme.surface)

            Text(verbatim: initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(StarkfinTheme.text)
        }
        .frame(width: size, height: size)
    }
}

/// The small lock at the bottom right of a Who's Watching tile's artwork: opening the tile asks for a PIN.
struct StarkfinLockBadge: View {

    let size: CGFloat

    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: size * 0.11, weight: .semibold))
            .foregroundStyle(StarkfinTheme.text)
            .padding(size * 0.06)
            .background(Circle().fill(StarkfinTheme.surface))
            .overlay(Circle().strokeBorder(StarkfinTheme.border, lineWidth: 2))
    }
}
