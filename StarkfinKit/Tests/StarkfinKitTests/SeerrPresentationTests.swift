//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

struct SeerrPresentationTests {

    @Test
    func `tmdb image urls at display size`() {
        #expect(
            TMDBImage.url(path: "/d5NXSklXo0qyIYkgV94XAgMIckC.jpg", size: .poster)?.absoluteString
                == "https://image.tmdb.org/t/p/w342/d5NXSklXo0qyIYkgV94XAgMIckC.jpg"
        )
        #expect(
            TMDBImage.url(path: "/iopYFB1b6Bh7FWZh3onQhph1sih.jpg", size: .backdrop)?.absoluteString
                == "https://image.tmdb.org/t/p/w1280/iopYFB1b6Bh7FWZh3onQhph1sih.jpg"
        )
        #expect(TMDBImage.url(path: "poster.jpg", size: .largePoster)?.absoluteString == "https://image.tmdb.org/t/p/w500/poster.jpg")
    }

    /// A Seerr that hosts its own pictures (the App Review server's stand-in) sends whole https addresses.
    @Test
    func `a full https address is used as it is`() {
        #expect(
            TMDBImage.url(path: "https://example.test/seerr-art/paper-comets-poster.jpg", size: .poster)?.absoluteString
                == "https://example.test/seerr-art/paper-comets-poster.jpg"
        )
        #expect(TMDBImage.url(path: " HTTPS://example.test/a.jpg ", size: .backdrop)?.absoluteString == "HTTPS://example.test/a.jpg")
        // Plain http is never loaded as it is.
        #expect(TMDBImage.url(path: "http://example.test/a.jpg", size: .poster)?.absoluteString != "http://example.test/a.jpg")
    }

    @Test
    func `no url without a path`() {
        #expect(TMDBImage.url(path: nil, size: .poster) == nil)
        #expect(TMDBImage.url(path: "  ", size: .poster) == nil)
    }

    @Test
    func `movie details line`() throws {
        let movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.movie)
        let metadata = HeroMetadata(seerr: movie, mediaType: .movie)

        #expect(metadata.kind == .movie)
        #expect(HeroMetadataFormatter.line(for: metadata) == "2021 · 2h 35m · ★ 7.8")
    }

    @Test
    func `show details line`() throws {
        var show = try SeerrJSON.decode(SeerrMediaDetails.self, from: SeerrFixtures.tv)
        #expect(HeroMetadataFormatter.line(for: HeroMetadata(seerr: show, mediaType: .tv)) == "2022 · 3 Seasons · ★ 8.4")

        // Without numberOfSeasons, count regular seasons only.
        show.numberOfSeasons = nil
        #expect(HeroMetadata(seerr: show, mediaType: .tv).seasonCount == 3)
    }

    @Test
    func `missing dates and ratings are omitted`() {
        let bare = SeerrMediaDetails(id: 1, title: "Untitled", releaseDate: "")
        #expect(HeroMetadataFormatter.line(for: HeroMetadata(seerr: bare, mediaType: .movie)).isEmpty)
    }
}
