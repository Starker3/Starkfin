//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

/// What a Play sends to a TV (iOS part 4 spec §1; plan rulings P2 and P3).
struct CompanionPlayRulesTests {

    @Test
    func `resume sends where it was left, less the resume offset`() {
        let input = CompanionPlayInput(itemID: "movie-1", savedPositionTicks: 6_000_000_000, resumeOffsetTicks: 50_000_000)

        #expect(
            CompanionPlayRules.request(for: input)
                == CompanionPlayRequest(command: .playNow, itemIDs: ["movie-1"], startPositionTicks: 5_950_000_000)
        )
    }

    @Test
    func `resume never starts before zero`() {
        let input = CompanionPlayInput(itemID: "movie-1", savedPositionTicks: 30_000_000, resumeOffsetTicks: 50_000_000)

        #expect(CompanionPlayRules.startPositionTicks(for: input) == 0)
    }

    @Test
    func `play from beginning sends zero`() {
        let input = CompanionPlayInput(itemID: "movie-1", startTicks: 0, savedPositionTicks: 6_000_000_000)

        #expect(CompanionPlayRules.request(for: input)?.startPositionTicks == 0)
    }

    @Test
    func `a start the Play asked for is sent as it is`() {
        let input = CompanionPlayInput(itemID: "movie-1", startTicks: 1_200_000_000, savedPositionTicks: 6_000_000_000)

        #expect(CompanionPlayRules.request(for: input)?.startPositionTicks == 1_200_000_000)
    }

    @Test
    func `nothing saved starts at zero`() {
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1"))?.startPositionTicks == 0)
        #expect(
            CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", savedPositionTicks: 0))?.startPositionTicks == 0
        )
    }

    @Test
    func `the chosen version is sent, and none by default`() {
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", mediaSourceID: "source-2"))?
            .mediaSourceID == "source-2")
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1"))?.mediaSourceID == nil)
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", mediaSourceID: ""))?.mediaSourceID == nil)
    }

    @Test
    func `chosen tracks are sent, subtitles off as -1, and none by default`() {
        let chosen = CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", audioStreamIndex: 2, subtitleStreamIndex: -1))
        #expect(chosen?.audioStreamIndex == 2)
        #expect(chosen?.subtitleStreamIndex == -1)

        let unchosen = CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1"))
        #expect(unchosen?.audioStreamIndex == nil)
        #expect(unchosen?.subtitleStreamIndex == nil)

        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", audioStreamIndex: -1))?.audioStreamIndex == nil)
    }

    @Test
    func `shuffle sends the title with PlayShuffle and nothing else`() {
        let input = CompanionPlayInput(
            itemID: "series-1",
            isShuffle: true,
            savedPositionTicks: 6_000_000_000,
            mediaSourceID: "source-2",
            audioStreamIndex: 2
        )

        #expect(CompanionPlayRules.request(for: input) == CompanionPlayRequest(command: .playShuffle, itemIDs: ["series-1"]))
    }

    @Test
    func `no item gives no request`() {
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: nil)) == nil)
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "")) == nil)
    }

    @Test
    func `a negative start is sent as zero`() {
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", startTicks: -5))?.startPositionTicks == 0)
    }

    @Test
    func `a negative resume offset counts as zero`() {
        let input = CompanionPlayInput(itemID: "movie-1", savedPositionTicks: 6_000_000_000, resumeOffsetTicks: -50_000_000)

        #expect(CompanionPlayRules.startPositionTicks(for: input) == 6_000_000_000)
    }

    @Test
    func `a subtitle index below minus one isn't sent`() {
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "movie-1", subtitleStreamIndex: -2))?.subtitleStreamIndex == nil)
    }

    @Test
    func `a blank item id gives no request`() {
        #expect(CompanionPlayRules.request(for: CompanionPlayInput(itemID: "   ")) == nil)
    }
}
