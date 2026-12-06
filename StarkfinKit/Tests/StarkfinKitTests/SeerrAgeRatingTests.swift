//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
@testable import StarkfinKit
import Testing

struct SeerrAgeRatingTests {

    // MARK: Tables

    @Test
    func `australian labels score like jellyfin's table`() {
        #expect(SeerrAgeRating.score("G", country: "AU") == 0)
        #expect(SeerrAgeRating.score("PG", country: "AU") == 15)
        #expect(SeerrAgeRating.score("M", country: "AU") == 15)
        #expect(SeerrAgeRating.score("MA 15+", country: "AU") == 15)
        #expect(SeerrAgeRating.score("R 18+", country: "AU") == 18)
        #expect(SeerrAgeRating.score("X 18+", country: "AU") == 1000)
        #expect(SeerrAgeRating.score("RC", country: "AU") == 1001)
    }

    @Test
    func `american labels score like jellyfin's table`() {
        #expect(SeerrAgeRating.score("G", country: "US") == 0)
        #expect(SeerrAgeRating.score("TV-Y", country: "US") == 0)
        #expect(SeerrAgeRating.score("TV-G", country: "US") == 0)
        #expect(SeerrAgeRating.score("TV-Y7", country: "US") == 7)
        #expect(SeerrAgeRating.score("PG", country: "US") == 10)
        #expect(SeerrAgeRating.score("TV-PG", country: "US") == 10)
        #expect(SeerrAgeRating.score("PG-13", country: "US") == 13)
        #expect(SeerrAgeRating.score("TV-14", country: "US") == 14)
        #expect(SeerrAgeRating.score("R", country: "US") == 17)
        #expect(SeerrAgeRating.score("TV-MA", country: "US") == 17)
        #expect(SeerrAgeRating.score("NC-17", country: "US") == 17)
    }

    @Test
    func `labels match whatever their spacing and case`() {
        #expect(SeerrAgeRating.score("R18+", country: "AU") == 18)
        #expect(SeerrAgeRating.score(" r 18+ ", country: "au") == 18)
        #expect(SeerrAgeRating.score("MA15+", country: "AU") == 15)
        #expect(SeerrAgeRating.score("tv-ma", country: "US") == 17)
        #expect(SeerrAgeRating.score("TV-PG-DLS", country: "US") == 10)
    }

    @Test
    func `unknown labels and countries have no score`() {
        #expect(SeerrAgeRating.score("", country: "AU") == nil)
        #expect(SeerrAgeRating.score("NR", country: "US") == nil)
        #expect(SeerrAgeRating.score("12A", country: "GB") == nil)
    }

    // MARK: Picking a title's score

    @Test
    func `a movie takes its strictest australian rating`() {
        let details = movie([
            ("US", ["PG"]),
            ("AU", ["", "M", "MA 15+"]),
        ])

        #expect(SeerrAgeRating.score(for: details) == 15)
    }

    @Test
    func `a movie with no australian rating falls back to the american one`() {
        #expect(SeerrAgeRating.score(for: movie([("AU", [""]), ("US", ["PG-13", "R"])])) == 17)
    }

    @Test
    func `a series takes its australian rating, then the american one`() {
        #expect(SeerrAgeRating.score(for: series([("US", "TV-MA"), ("AU", "G")])) == 0)
        #expect(SeerrAgeRating.score(for: series([("GB", "15"), ("US", "TV-Y7")])) == 7)
    }

    @Test
    func `a title with no usable rating has no score`() {
        #expect(SeerrAgeRating.score(for: SeerrMediaDetails(id: 1)) == nil)
        #expect(SeerrAgeRating.score(for: movie([("GB", ["15"]), ("AU", ["NR"])])) == nil)
        #expect(SeerrAgeRating.score(for: series([("AU", "")])) == nil)
    }

    // MARK: Who sees it

    @Test
    func `no limit shows everything, rated or not`() {
        #expect(SeerrAgeRating.allows(score: nil, limit: nil))
        #expect(SeerrAgeRating.allows(score: 1001, limit: nil))
    }

    @Test
    func `a limit shows titles at or under it and hides unrated ones`() {
        #expect(SeerrAgeRating.allows(score: 0, limit: 0))
        #expect(!SeerrAgeRating.allows(score: 7, limit: 0))
        #expect(SeerrAgeRating.allows(score: 15, limit: 15))
        #expect(!SeerrAgeRating.allows(score: 17, limit: 15))
        #expect(!SeerrAgeRating.allows(score: nil, limit: 18))
    }

    // MARK: Decoding

    @Test
    func `movie and series ratings decode from seerr details`() throws {
        let movieJSON = Data(#"""
        {"id":1,"title":"A","releases":{"results":[{"iso_3166_1":"AU","release_dates":[{"certification":"M","type":3},{"certification":""}]}]}}
        """#.utf8)
        let seriesJSON = Data(#"""
        {"id":2,"name":"B","contentRatings":{"results":[{"iso_3166_1":"AU","rating":"G"},{"iso_3166_1":"US"}]}}
        """#.utf8)

        let movie = try SeerrJSON.decode(SeerrMediaDetails.self, from: movieJSON)
        let series = try SeerrJSON.decode(SeerrMediaDetails.self, from: seriesJSON)

        #expect(movie.releases?.results?.first?.releaseDates?.map(\.certification) == ["M", ""])
        #expect(series.contentRatings?.results?.map(\.rating) == ["G", nil])
        #expect(SeerrAgeRating.score(for: movie) == 15)
        #expect(SeerrAgeRating.score(for: series) == 0)
    }

    // MARK: Helpers

    private func movie(_ countries: [(String, [String])]) -> SeerrMediaDetails {
        var details = SeerrMediaDetails(id: 1, title: "Movie")
        details.releases = SeerrReleases(results: countries.map { country, certifications in
            SeerrCountryReleases(
                country: country,
                releaseDates: certifications.map { SeerrReleaseDate(certification: $0) }
            )
        })
        return details
    }

    private func series(_ ratings: [(String, String)]) -> SeerrMediaDetails {
        var details = SeerrMediaDetails(id: 2, name: "Series")
        details.contentRatings = SeerrContentRatings(results: ratings.map { SeerrContentRating(country: $0, rating: $1) })
        return details
    }
}
