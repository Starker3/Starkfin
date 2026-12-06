//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// swiftformat:options --header ignore

import Foundation
import JellyfinAPI
import StarkfinKit

/// Starkfin (Apple TV and iOS): a track change from the phone that arrives while the TV is still loading is held,
/// then applied once the player can take it (track selection spec, rule 5). Upstream dropped it silently
/// (`MediaPlayerItem.selectTracks` returns while `canSelectTracks` is false), while the phone showed it as applied.
/// Applied, it's a pick like any other, so the show memory stores it (rule 4).
///
/// While a phone's Play is still being fetched, a change belongs to that Play, not to the session that's up: there's
/// no session for it yet, and another title may still be playing. The Play's paths report it (`expectPlay`,
/// `playStarted`, `playDropped`), so the change is held for the sent item and never applied to the old title or
/// written to its show's memory (QA item 9).
@MainActor
final class StarkfinRemoteTrackHold {

    static let shared = StarkfinRemoteTrackHold()

    private enum Readiness {
        case waiting
        case ready(MediaPlayerItem)
        case gone
    }

    private var hold = RemoteTrackHold()
    private var readiness: ObservationToken?

    /// A phone's Play of `itemID` arrived: until it's reported started or dropped (or about 30 s pass), track changes
    /// are held for it. Call after the Play's item guard; it replaces an earlier pending Play and what was held.
    func expectPlay(itemID: String) {
        readiness?.cancel()
        readiness = nil
        hold.expect(itemID: itemID)
    }

    /// The Play of `itemID` started `session` (`PlayMediaAction` creates it at once). What was held for it is applied
    /// when its item is ready, and only if that item is the one sent: a series' next up drops it. Another item's
    /// start (a deep link, a trailer) changes nothing.
    func playStarted(itemID: String, session: MediaSession?) {
        guard hold.started(itemID: itemID) else { return }
        guard let session, !hold.isEmpty else {
            hold.clear()
            return
        }

        watch(session)
    }

    /// The Play of `itemID` was dropped (failed, or the profile changed or a Stop came while it was fetched): it and
    /// what was held for it are cleared.
    func playDropped(itemID: String) {
        hold.dropped(itemID: itemID)
    }

    /// Applies a phone's track change to `session` now if its item can take it, else holds it for the item it's
    /// loading and applies it when that item is ready. While a Play is pending, it's held for that Play instead, and
    /// `session` isn't touched.
    func apply(audio: Int? = nil, subtitle: Int? = nil, to session: MediaSession?) {
        if hold.holdForPendingPlay(audio: audio, subtitle: subtitle) {
            return
        }

        guard let session, session.state != .stopped, session.state != .error else { return }

        if hold.isEmpty, let item = session.playbackItem, item.canSelectTracks {
            item.selectTracks(audio: audio, subtitle: subtitle)
            return
        }

        guard let itemID = session.intent.item.id else { return }

        hold.hold(audio: audio, subtitle: subtitle, for: itemID)
        watch(session)
    }

    private func watch(_ session: MediaSession) {
        readiness?.cancel()
        readiness = nil

        // Called at once, then on every change it read. A ready item is handled immediately.
        let token = ObservationToken { [weak session] () -> Readiness in
            guard let session, session.state != .stopped, session.state != .error else { return .gone }
            guard let item = session.playbackItem, item.canSelectTracks else { return .waiting }

            return .ready(item)
        } onChange: { [weak self] readiness in
            self?.update(readiness)
        }

        if hold.isEmpty {
            token.cancel()
        } else {
            readiness = token
        }
    }

    private func update(_ state: Readiness) {
        switch state {
        case .waiting:
            return

        case .gone:
            hold.clear()

        case let .ready(item):
            if let picks = hold.take(for: item.baseItem.id ?? "") {
                item.selectTracks(audio: picks.audio, subtitle: picks.subtitle)
            }
        }

        readiness?.cancel()
        readiness = nil
    }
}
