//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Combine
import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import Observation

extension Container {

    var starkfinPlayQueue: Factory<StarkfinPlayQueue> {
        self { MainActor.assumeIsolated { StarkfinPlayQueue() } }.singleton
    }
}

/// The queue Jellyfin's `PlayNext` and `PlayLast` fill (Home Assistant's "play Cars next" and "add Cars
/// to the queue"). It sits in front of the session's episode queue: when an item ends, or on
/// any "next" (`NextTrack`, the Next button, the remote), the head of this queue plays if there is one,
/// otherwise the next episode as before.
/// The ordering rules are StarkfinKit's `PlayQueue`.
///
/// The queue belongs to one media session. It empties when that session stops (Stop, Back out of the
/// player, or a PlayNow replacing it), and on sign-out or a profile switch.
///
/// Observable through `revision` only, so a SwiftUI view that asks `takesOverAdvance` (the paused
/// overlay's Next button) redraws when the queue changes, with no polling (NER-865).
@MainActor
@Observable
final class StarkfinPlayQueue {

    /// For upstream files, which don't import FactoryKit.
    static var shared: StarkfinPlayQueue {
        Container.shared.starkfinPlayQueue()
    }

    enum Command {

        case playNext
        case playLast
    }

    private let queue = PlayQueue<PlaybackIntent>()
    private let logger = Logger.swiftfin()

    @ObservationIgnored
    private weak var session: MediaSession?
    @ObservationIgnored
    private var sessionObservation: AnyCancellable?

    private let changeSubject = PassthroughSubject<Void, Never>()

    /// Goes up with every change, alongside `changes`. `PlayQueue` itself isn't observable.
    private var revision = 0

    /// PlayNext/PlayLast commands run one at a time, in the order they arrived (review S3).
    let commands = SerialTaskQueue()

    /// Goes up whenever the queue is cleared (Stop, the player closing or replaced, a profile switch),
    /// so a command still being looked up can tell (review S2).
    @ObservationIgnored
    private(set) var clearCount = 0

    /// Fires when the queue changes, so the progress reporter can tell the server straight away.
    var changes: AnyPublisher<Void, Never> {
        changeSubject.eraseToAnyPublisher()
    }

    func add(_ itemIDs: [String], _ command: Command, to session: MediaSession) {
        bind(to: session)

        switch command {
        case .playNext:
            queue.playNext(itemIDs)
        case .playLast:
            queue.playLast(itemIDs)
        }

        didChange()
    }

    /// A remote PlayNow's ids after its first item (NER-995): they play in this order after what's
    /// playing, and playback stops at the end of the list rather than the series carrying on.
    func addList(_ itemIDs: [String], to session: MediaSession) {
        bind(to: session)
        queue.playList(itemIDs)
        didChange()
    }

    /// Follows `session` before anything is added, so the player it replaced stopping can't clear the
    /// queue for it, and a Stop or a close from now on shows in `clearCount` (NER-995 review).
    func follow(_ session: MediaSession) {
        bind(to: session)
    }

    func clear() {
        clearCount += 1
        sessionObservation = nil
        session = nil

        // Always clear, even when empty: it also cancels a lookup that's in flight.
        let hadContent = queue.hasEntries || queue.savedContinuation != nil || queue.endsAfterEntries
        queue.clear()

        if hadContent {
            didChange()
        }
    }

    /// Whether this queue decides what `session` plays next, rather than its episode queue alone.
    func takesOverAdvance(for session: MediaSession, isAutomatic: Bool) -> Bool {
        // Read first, so a view asking this redraws when the queue changes, whatever the answer (NER-865).
        _ = revision

        guard self.session === session else { return false }

        return queue.takesOverAdvance(continuesEpisodes: continuesEpisodes(session, isAutomatic: isAutomatic))
    }

    /// The last item of a PlayNow's list is what `session` plays: nothing follows it, not even the next
    /// episode, so no Next button or command is offered (NER-995).
    func isAtEndOfList(for session: MediaSession) -> Bool {
        _ = revision

        return self.session === session && queue.isAtEndOfList
    }

    /// What takes what `session` plays next off the queue, looking it up with the profile's token. An
    /// entry that can't be played (not visible to a Restricted profile, deleted, a folder) is logged and
    /// skipped. The lookup holds what it needs from `session`, not the session itself, so a closed
    /// player isn't kept alive while it waits on the network (review N4).
    func nextLookup(after session: MediaSession, isAutomatic: Bool) -> () async -> PlaybackIntent? {
        let episodeNext = session.queue?.nextItem
        let currentItemID = session.item.id
        let bitrate = session.playbackBitrate
        let userSession = session.userSession
        let continuesEpisodes = continuesEpisodes(session, isAutomatic: isAutomatic)

        return { [self] in
            await next(
                episodeNext: episodeNext,
                currentItemID: currentItemID,
                bitrate: bitrate,
                userSession: userSession,
                continuesEpisodes: continuesEpisodes
            )
        }
    }

    private func next(
        episodeNext: PlaybackIntent?,
        currentItemID: String?,
        bitrate: PlaybackBitrate,
        userSession: UserSession,
        continuesEpisodes: Bool
    ) async -> PlaybackIntent? {
        let next = await queue.next(
            episodeNext: episodeNext,
            continuesEpisodes: continuesEpisodes,
            resolve: { [logger] itemID in
                var intent = try await userSession.starkfinPlaybackIntent(itemID: itemID)

                // A series queued while one of its episodes plays can come back as that episode: its stop
                // hasn't reached the server yet. Play the episode after it instead. An item queued by its
                // own id plays again, as asked (review N1).
                if intent.item.id == currentItemID, intent.item.id != itemID {
                    guard let episodeNext else {
                        throw ErrorMessage("Item \(itemID) is what's playing, with nothing after it")
                    }

                    logger.info("Queued item \(itemID) is what's playing; playing the episode after it")
                    return episodeNext
                }

                intent.configuration.requestedBitrate = bitrate
                return intent
            },
            didSkip: { [logger] itemID, error in
                logger.error(
                    "Skipped a queued item that can't be played",
                    metadata: [
                        "itemID": .string(itemID),
                        "error": .string(error.localizedDescription),
                    ]
                )
            }
        )

        if let nextID = next?.item.id {
            queue.forgetSavedContinuation { $0.item.id == nextID }
        }

        didChange()

        return next
    }

    /// The server's `NowPlayingQueue` for `session`: the queued items, then its next episode.
    ///
    /// A stop report leaves the next episode out (`includesNextEpisode`): between items it's still the
    /// next episode of the item that's ending, which is stale once the next item starts. Jellyfin 12.x only
    /// stores the queue from stop reports, so that one is what `GET /Sessions` shows until the next stop.
    func nowPlayingQueue(for session: MediaSession, includesNextEpisode: Bool = true) -> [QueueItem] {
        guard session.state != .stopped else { return [] }

        // With episode autoplay off the next episode doesn't play by itself, so it isn't reported (review N5).
        let continuesEpisodes = continuesEpisodes(session, isAutomatic: true)
        let episodeNext = includesNextEpisode && continuesEpisodes ? session.queue?.nextItem : nil

        guard self.session === session else {
            return episodeNext?.item
                .id
                .map { [QueueItem(id: $0, playlistItemID: PlayQueue<PlaybackIntent>.episodeNextPlaylistItemID)] } ?? []
        }

        return queue.reportedQueue(episodeNext: episodeNext, continuesEpisodes: continuesEpisodes, id: \.item.id)
            .map { QueueItem(id: $0.itemID, playlistItemID: $0.playlistItemID) }
    }

    private func didChange() {
        revision += 1
        changeSubject.send()
    }

    /// Queued items play even with episode autoplay off; the next episode only plays by itself when it's on.
    private func continuesEpisodes(_ session: MediaSession, isAutomatic: Bool) -> Bool {
        !isAutomatic || session.userSession.user.data.configuration?.enableNextEpisodeAutoPlay == true
    }

    /// The queue follows one media session. A different one means the old one has gone, so its queue goes too.
    private func bind(to session: MediaSession) {
        guard self.session !== session else { return }

        queue.clear()
        self.session = session

        sessionObservation = session.core
            .statePublisher
            .sink { [weak self, weak session] state in
                guard state == .stopped, let self, let session, self.session === session else { return }

                clear()
            }
    }
}

@MainActor
extension UserSessionManager {

    var starkfinPlayQueue: StarkfinPlayQueue {
        StarkfinPlayQueue.shared
    }

    /// `PlayNext` and `PlayLast` from the server. While something plays, the items join the queue; with
    /// nothing playing (Home, a detail page, the player closed) the first playable one plays as PlayNow
    /// would and the rest are queued after it.
    ///
    /// Commands run one at a time, in the order they arrived (review S3). What a command does is decided
    /// after its lookups, from what happened meanwhile (`PlayQueueCommand`, review S2): if the playback
    /// it arrived during has stopped, closed or been replaced, or the queue was cleared, it's dropped.
    func starkfinQueue(itemIDs: [String], command: StarkfinPlayQueue.Command, userSession: UserSession) {
        guard itemIDs.isNotEmpty else {
            // The server leaves out items this profile can't see, so a forbidden item arrives as none.
            logger.warning("\(command) had no item this profile can play")
            return
        }

        let playQueue = starkfinPlayQueue
        let arrivalSession = starkfinPlayingSession(for: userSession)
        let arrivedWhilePlaying = arrivalSession != nil
        let arrivalClearCount = playQueue.clearCount

        playQueue.commands.enqueue { [weak self, weak arrivalSession] in
            guard let self else { return }

            let queuedIDs = await starkfinQueuedIDs(for: itemIDs, userSession: userSession)

            guard currentSession === userSession else {
                logger.info("Dropped \(command): the profile changed while it was looked up")
                return
            }

            let playingSession = starkfinPlayingSession(for: userSession)
            let action = PlayQueueCommand.action(
                arrivedWhilePlaying: arrivedWhilePlaying,
                thatSessionStillPlaying: arrivalSession != nil && playingSession === arrivalSession,
                somethingPlayingNow: playingSession != nil,
                clearedSinceArrival: playQueue.clearCount != arrivalClearCount
            )

            switch action {
            case .queue:
                guard let playingSession else { return }

                playQueue.add(queuedIDs, command, to: playingSession)
                logger.info("Queued \(queuedIDs.count) item(s) with \(command)")

            case .playNow:
                await starkfinPlayFirst(of: queuedIDs, userSession: userSession, clearCount: arrivalClearCount)

            case .drop:
                // A stream that fails mid-lookup drops the command too: the error screen offers a retry (review N-A).
                if arrivalSession?.state == .error {
                    logger.info("Dropped \(command): playback failed while it was looked up")
                } else {
                    logger.info("Dropped \(command): playback stopped or changed while it was looked up")
                }
            }
        }
    }

    /// What's playing for `userSession`, if anything: not stopped, not on the error screen.
    private func starkfinPlayingSession(for userSession: UserSession) -> MediaSession? {
        guard let mediaSession = mediaPlayerManager.currentSession,
              mediaSession.userSession === userSession,
              mediaSession.state != .stopped,
              mediaSession.state != .error
        else { return nil }

        return mediaSession
    }

    /// Plays the first item that can be played and queues the rest to follow it. A Stop during the
    /// lookups (`clearCount` moves on) or a profile switch cancels it, between lookups too.
    private func starkfinPlayFirst(of itemIDs: [String], userSession: UserSession, clearCount: Int) async {
        let playQueue = starkfinPlayQueue

        for (index, itemID) in itemIDs.enumerated() {
            // A Stop or a profile switch ends the search here, rather than after a long list of items that
            // can't be played has been looked up one by one, holding up the commands behind it (review N-B).
            guard currentSession === userSession, playQueue.clearCount == clearCount else {
                logger.info("Dropped a queued play: stopped or the profile changed while it was looked up")
                return
            }

            let intent: PlaybackIntent

            do {
                intent = try await userSession.starkfinPlaybackIntent(itemID: itemID)
            } catch {
                logger.error(
                    "Unable to play item remotely",
                    metadata: [
                        "itemID": .string(itemID),
                        "error": .string(error.localizedDescription),
                    ]
                )
                continue
            }

            guard currentSession === userSession else {
                logger.info("Dropped a queued play: the profile changed while it was looked up")
                return
            }
            guard playQueue.clearCount == clearCount else {
                logger.info("Dropped a queued play: stopped while it was looked up")
                return
            }

            let action = PlayMediaAction { [routePublisher] route in
                routePublisher.send(route)
            }

            action(intent: intent)

            let rest = Array(itemIDs.dropFirst(index + 1))
            guard rest.isNotEmpty else { return }

            if let mediaSession = mediaPlayerManager.currentSession {
                playQueue.add(rest, .playNext, to: mediaSession)
            } else {
                logger.warning("No player opened, so \(rest.count) item(s) weren't queued")
            }
            return
        }
    }

    /// A remote `PlayNow` with several ids (NER-995): the server sends a phone's Shuffle as a PlayNow of a
    /// shuffled list, and "play all" from other apps as a PlayNow of the whole list. The item at the start
    /// index plays at once, as a single PlayNow does (with the command's version and start position).
    /// Then the ids after it are queued to follow it in the order sent (`RemotePlayNow`), and playback
    /// stops at the end of the list rather than the series carrying on (`PlayQueue.playList`). An
    /// episode followed by the rest of its series in order queues nothing: the episode queue plays those
    /// and stops at the same place.
    ///
    /// The start item doesn't wait for the series lookup or for PlayNext/PlayLast commands. Queueing the
    /// rest runs with those commands, one at a time in the order they arrived: a PlayNext/PlayLast sent
    /// after the PlayNow joins the list (PlayLast after its end), while one that arrived during the
    /// playback this replaced is dropped. A Stop sent while the start item or the series is looked up is
    /// honoured, as for a queued play (`clearCount`): nothing more plays or is queued.
    func starkfinPlayNow(
        itemIDs: [String],
        startIndex: Int?,
        mediaSourceID: String?,
        startPositionTicks: Int?,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        userSession: UserSession
    ) {
        guard let split = RemotePlayNow.split(itemIDs, startIndex: startIndex) else { return }

        let playQueue = starkfinPlayQueue
        let arrivalClearCount = playQueue.clearCount

        Task { @MainActor [weak self] in
            guard let self else { return }

            let intent: PlaybackIntent

            do {
                // Starkfin: the phone's tracks go to the start item only; queued items follow the normal rules
                // (track selection spec, rule 5).
                intent = try await userSession.starkfinPlaybackIntent(
                    itemID: split.startID,
                    mediaSourceID: mediaSourceID,
                    startPositionTicks: startPositionTicks,
                    audioStreamIndex: audioStreamIndex,
                    subtitleStreamIndex: subtitleStreamIndex
                )
            } catch {
                logger.error(
                    "Unable to play item remotely",
                    metadata: [
                        "itemID": .string(split.startID),
                        "error": .string(error.localizedDescription),
                    ]
                )
                // Starkfin: a track change held for this Play is dropped with it (track selection spec, rule 5).
                StarkfinRemoteTrackHold.shared.playDropped(itemID: split.startID)
                return
            }

            // A command fetched for a previous login cannot start playback for the new user.
            guard currentSession === userSession else {
                logger.info("Dropped a PlayNow: the profile changed while it was looked up")
                StarkfinRemoteTrackHold.shared.playDropped(itemID: split.startID)
                return
            }
            guard playQueue.clearCount == arrivalClearCount else {
                logger.info("Dropped a PlayNow: stopped while it was looked up")
                StarkfinRemoteTrackHold.shared.playDropped(itemID: split.startID)
                return
            }

            starkfinRememberPhonePicks(
                for: intent,
                sentItemID: split.startID,
                sentMediaSourceID: mediaSourceID,
                audio: audioStreamIndex,
                subtitle: subtitleStreamIndex,
                userSession: userSession
            )

            let action = PlayMediaAction { [routePublisher] route in
                routePublisher.send(route)
            }

            action(intent: intent)
            // Starkfin: a track change held for this Play waits for its item (track selection spec, rule 5).
            StarkfinRemoteTrackHold.shared.playStarted(itemID: split.startID, session: mediaPlayerManager.currentSession)

            guard split.following.isNotEmpty else { return }
            guard let startedSession = mediaPlayerManager.currentSession else {
                logger.warning("No player opened, so \(split.following.count) item(s) weren't queued")
                return
            }

            playQueue.follow(startedSession)

            let startedClearCount = playQueue.clearCount
            let startItem = intent.item

            playQueue.commands.enqueue { [weak self, weak startedSession] in
                guard let self else { return }

                let queuedIDs = await starkfinQueuedAfterStart(split.following, start: startItem, userSession: userSession)

                guard currentSession === userSession,
                      playQueue.clearCount == startedClearCount,
                      let startedSession,
                      mediaPlayerManager.currentSession === startedSession,
                      startedSession.state != .stopped
                else {
                    logger.info("Dropped the rest of a PlayNow: playback stopped or changed while it was looked up")
                    return
                }
                guard queuedIDs.isNotEmpty else { return }

                playQueue.addList(queuedIDs, to: startedSession)
                logger.info("Queued \(queuedIDs.count) item(s) after a PlayNow, stopping at the end")
            }
        }
    }

    /// The ids of a PlayNow to queue after its start item (`RemotePlayNow.queuedAfterStart`). If the start
    /// item's series can't be looked up, everything is queued as sent: it still plays in that order.
    private func starkfinQueuedAfterStart(
        _ following: [String],
        start: BaseItemDto,
        userSession: UserSession
    ) async -> [String] {
        guard following.isNotEmpty else { return [] }
        guard start.type == .episode, let startID = start.id, let seriesID = start.seriesID else { return following }

        do {
            let parameters = Paths.GetEpisodesParameters(
                userID: userSession.user.id,
                isMissing: false,
                enableImages: false,
                enableUserData: false
            )
            let episodeIDs = try await userSession.send(Paths.getEpisodes(seriesID: seriesID, parameters: parameters))
                .value
                .items?
                .filter { $0.locationType != .virtual }
                .compactMap(\.id) ?? []

            return RemotePlayNow.queuedAfterStart(following: following, startID: startID, seriesEpisodeIDs: episodeIDs)
        } catch {
            logger.warning(
                "Couldn't look up the series of a PlayNow's first episode; queueing the rest as sent",
                metadata: ["error": .string(error.localizedDescription)]
            )
            return following
        }
    }

    /// Undoes the server's expansion of a series, season or episode into a list of episodes
    /// (`PlayQueueExpansion`). A lookup that fails leaves that id as it came.
    private func starkfinQueuedIDs(for itemIDs: [String], userSession: UserSession) async -> [String] {
        guard itemIDs.count > 1 else { return itemIDs }

        var queuedIDs: [String] = []
        var rest = itemIDs[...]

        while let first = rest.first {
            do {
                let parameters = Paths.GetItemsParameters(
                    userID: userSession.user.id,
                    ids: [first],
                    enableImages: false
                )
                let item = try await userSession.send(Paths.getItems(parameters: parameters)).value.items?.first

                guard let item, item.type == .episode, let seriesID = item.seriesID else {
                    queuedIDs.append(first)
                    rest = rest.dropFirst()
                    continue
                }

                let episodeParameters = Paths.GetEpisodesParameters(
                    userID: userSession.user.id,
                    isMissing: false,
                    enableImages: false,
                    enableUserData: false
                )
                let episodes = try await userSession.send(Paths.getEpisodes(seriesID: seriesID, parameters: episodeParameters))
                    .value
                    .items?
                    .filter { $0.locationType != .virtual }
                    .compactMap { episode in episode.id.map { PlayQueueExpansion.Episode(id: $0, seasonID: episode.seasonID) } } ?? []

                let collapsed = PlayQueueExpansion.collapse(rest, seriesID: seriesID, seriesEpisodes: episodes)
                queuedIDs.append(collapsed.queuedID)
                rest = rest.dropFirst(max(collapsed.count, 1))
            } catch {
                queuedIDs.append(first)
                rest = rest.dropFirst()
            }
        }

        if queuedIDs.count != itemIDs.count {
            logger.info("Queued \(itemIDs.count) item(s) from the server as \(queuedIDs)")
        }

        return queuedIDs
    }
}
