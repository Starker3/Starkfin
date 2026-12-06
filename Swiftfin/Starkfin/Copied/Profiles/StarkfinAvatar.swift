//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Copied from Swiftfin tvOS/Starkfin/Profiles/StarkfinAvatar.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Nuke
import SwiftUI

/// Loads a stored user's avatar: their built-in Starkfin avatar if they chose one, else their
/// Jellyfin picture (primary image), decoded at display size.
enum StarkfinAvatarLoader {

    /// The avatar as a bitmap, for the sidebar's tab icon. `nil` when there's none or it can't load.
    /// `scale`: the view's `displayScale`, so a built-in avatar renders sharp on a 4K TV.
    @MainActor
    static func sidebarImage(user: UserState, server: ServerState, size: CGFloat, scale: CGFloat) async -> UIImage? {
        if let builtIn = user.starkfinBuiltInAvatar {
            let renderer = ImageRenderer(content: StarkfinBuiltInAvatarView(avatar: builtIn, size: size))
            renderer.scale = scale
            return renderer.uiImage
        }

        return await image(user: user, server: server, size: size, circular: true)
    }

    /// `nil` when the user has no avatar or it can't load.
    ///
    /// Server 12.3's `GET /UserImage` takes only `userId`, `tag` and `format` (no `maxWidth`), so the
    /// request asks Nuke for a thumbnail: Image I/O decodes straight to about display size instead of
    /// decoding the full image (spec 2: never decode full-size images). The processors then crop it
    /// square (and round it). Uses the `local` pipeline, like upstream's user images, so avatars also
    /// show offline.
    @MainActor
    static func image(user: UserState, server: ServerState, size: CGFloat, circular: Bool = false) async -> UIImage? {
        guard user.data.primaryImageTag != nil,
              let url = user.profileImageSource(client: server.client).url
        else { return nil }

        return await image(url: url, size: size, circular: circular)
    }

    /// Any avatar picture at `url`, decoded and cropped the same way: a household profile's picture in Homestead
    /// (NER-1082) as well as a Jellyfin user's. `nil` when it can't load (a 404 included); Nuke doesn't retry it.
    @MainActor
    static func image(url: URL, size: CGFloat, circular: Bool = false) async -> UIImage? {
        var processors: [any ImageProcessing] = [
            ImageProcessors.Resize(size: CGSize(width: size, height: size), contentMode: .aspectFill, crop: true),
        ]
        if circular {
            processors.append(ImageProcessors.Circle())
        }

        var request = ImageRequest(url: url, processors: processors)
        // A little over display size so the focused tile's 1.1x scale stays sharp.
        request.thumbnail = .init(
            size: CGSize(width: size * 1.1, height: size * 1.1),
            unit: .points,
            contentMode: .aspectFill
        )

        return try? await ImagePipeline.Swiftfin.local.image(for: request)
    }
}

/// A round avatar: the built-in Starkfin avatar the profile chose, else its Jellyfin picture with the
/// name's first letter as the placeholder. Solid fill, no blur.
/// The image comes back already round (`circular: true`); the circle clip is a guarantee on top, so a
/// picture can never show square (NER-1083).
struct StarkfinAvatar: View {

    @State
    private var image: UIImage?

    /// Follows My profile's avatar choice.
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

    private var initial: String {
        user.username.first.map { String($0).uppercased() } ?? ""
    }

    var body: some View {
        if let builtIn = BuiltInAvatar.stored(builtInAvatarID) {
            StarkfinBuiltInAvatarView(avatar: builtIn, size: size)
        } else {
            jellyfinPicture
        }
    }

    private var jellyfinPicture: some View {
        ZStack {
            Circle()
                .fill(StarkfinTheme.surface)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Text(verbatim: initial)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(StarkfinTheme.text)
            }
        }
        .frame(width: size, height: size)
        .task(id: user.id) {
            image = await StarkfinAvatarLoader.image(user: user, server: server, size: size, circular: true)
        }
    }
}

/// A built-in Starkfin avatar: its symbol in white on its colour, or its cartoon picture clipped to the circle
/// (NER-1080).
struct StarkfinBuiltInAvatarView: View {

    let avatar: BuiltInAvatar
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(starkfinRGB: avatar.color))

            switch avatar.artwork {
            case let .symbol(name):
                Image(systemName: name)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)

            case let .picture(name):
                Image(name)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
    }
}

/// A built-in avatar's row in a menu or picker: its title, with its symbol or a small round copy of its picture.
struct StarkfinBuiltInAvatarLabel: View {

    let avatar: BuiltInAvatar

    var body: some View {
        Label {
            Text(avatar.title)
        } icon: {
            switch avatar.artwork {
            case let .symbol(name):
                Image(systemName: name)
            case .picture:
                Image(uiImage: StarkfinBuiltInAvatarPicture.menuIcon(avatar))
            }
        }
    }
}

/// A cartoon avatar's picture outside SwiftUI's drawing (NER-1080).
@MainActor
enum StarkfinBuiltInAvatarPicture {

    /// Menus draw an image at its own size, so the 512 px picture is drawn once at icon size, round, and kept.
    private static var menuIcons: [String: UIImage] = [:]

    static func menuIcon(_ avatar: BuiltInAvatar) -> UIImage {
        if let icon = menuIcons[avatar.id] {
            return icon
        }

        #if os(tvOS)
        let side: CGFloat = 48
        #else
        let side: CGFloat = 28
        #endif

        let renderer = ImageRenderer(content: StarkfinBuiltInAvatarView(avatar: avatar, size: side))
        // Sharp on every screen these apps run on; the icon is tiny either way.
        renderer.scale = 3
        let icon = (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
        menuIcons[avatar.id] = icon
        return icon
    }
}

extension Color {

    /// An sRGB colour from 0xRRGGBB.
    init(starkfinRGB rgb: UInt32) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}
