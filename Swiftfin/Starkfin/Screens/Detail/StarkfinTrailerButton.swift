//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Detail/StarkfinTrailerButton.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Trailer (part 2 spec §3), shown only when there is one. One trailer plays straight away; several open a menu.
/// Honours upstream's "Trailers" setting (local, external or both).
struct StarkfinTrailerButton: View {

    struct Trailer: Identifiable {

        enum Kind {
            case local(BaseItemDto)
            case external(NamedURL)
        }

        let kind: Kind
        /// Its own name when that's unique and not just "Trailer", else "Trailer N" with its length or site
        /// (`TrailerLabels`, NER-905). Set by `trailers(for:enabled:)`, which sees the whole list.
        let title: String

        var id: String {
            switch kind {
            case let .local(item):
                "local-\(item.id ?? item.displayTitle)"
            case let .external(url):
                "external-\(url.url ?? url.name ?? "")"
            }
        }

        fileprivate var info: TrailerInfo {
            switch kind {
            case let .local(item):
                TrailerInfo(name: item.name, source: .server(seconds: item.runTimeTicks.map { Double($0) / 10_000_000 }))
            case let .external(url):
                TrailerInfo(name: url.name, source: .online(url: url.url))
            }
        }
    }

    @PlayMedia
    private var playMedia

    @State
    private var error: Error?

    let trailers: [Trailer]

    /// Local trailers first, then external ones, each only if enabled in Settings. External trailers are deduped by
    /// URL (servers often list one video several times), so a single real trailer plays straight away.
    @MainActor
    static func trailers(for base: ItemContentGroupProvider, enabled: TrailerSelection) -> [Trailer] {
        var kinds: [Trailer.Kind] = []

        if enabled.contains(.local) {
            kinds += base.localTrailers.map(Trailer.Kind.local)
        }
        if enabled.contains(.external) {
            var seenURLs = Set<String>()
            let external = (base.item.remoteTrailers ?? []).filter { trailer in
                guard let url = trailer.url else { return true }

                return seenURLs.insert(url).inserted
            }
            kinds += external.map(Trailer.Kind.external)
        }

        // Labelled together, so unnamed or same-named trailers are numbered across the list (NER-905).
        let unlabelled = kinds.map { Trailer(kind: $0, title: "") }
        let titles = TrailerLabels.titles(for: unlabelled.map(\.info), word: L10n.trailer)

        return zip(kinds, titles).map { Trailer(kind: $0, title: $1) }
    }

    private func play(_ trailer: Trailer) {
        switch trailer.kind {
        case let .local(item):
            guard let intent = item.getPlaybackIntent(userSession: nil) else {
                error = ErrorMessage(L10n.unableToOpenTrailer)
                return
            }

            playMedia(intent: intent)

        case let .external(url):
            // iOS: upstream's iOS trailer button opens the URL (YouTube or the browser); the Apple TV's
            // `ExternalTrailerURL` is tvOS-only.
            guard let urlString = url.url, let externalURL = URL(string: urlString),
                  UIApplication.shared.canOpenURL(externalURL)
            else {
                error = ErrorMessage(L10n.unableToOpenTrailer)
                return
            }

            UIApplication.shared.open(externalURL) { success in
                if !success {
                    error = ErrorMessage(L10n.unableToOpenTrailer)
                }
            }
        }
    }

    private var label: some View {
        Label(L10n.trailer, systemImage: "movieclapper")
            .labelStyle(StarkfinActionLabelStyle(shape: .circle))
    }

    var body: some View {
        Group {
            if trailers.count == 1, let trailer = trailers.first {
                Button {
                    play(trailer)
                } label: {
                    label
                }
            } else {
                Menu {
                    ForEach(trailers) { trailer in
                        Button(trailer.title, systemImage: "play.fill") {
                            play(trailer)
                        }
                    }
                } label: {
                    label
                }
            }
        }
        .errorMessage($error)
    }
}
