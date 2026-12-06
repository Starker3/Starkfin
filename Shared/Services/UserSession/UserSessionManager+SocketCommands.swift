//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import Foundation
import JellyfinAPI
import UIKit

extension UserSessionManager {

    func observeSocketCommands() {
        #if os(tvOS)
        // Starkfin: each command keeps the session whose socket it arrived on, and is dropped if another session
        // is current by the time it runs, so a PlayNow can't start as the next profile (review N4).
        starkfinObserveCommands(\.playCommands) { $0.onReceive(playCommand: $1) }
        starkfinObserveCommands(\.playstateCommands) { $0.onReceive(playstateCommand: $1) }
        starkfinObserveCommands(\.generalCommands) { $0.onReceive(generalCommand: $1) }
        #else
        $currentSession
            .map { session -> AnyPublisher<PlayRequest, Never> in
                session?.serverSocketManager.playCommands ?? Combine.Empty<PlayRequest, Never>().eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] command in
                Task { @MainActor in
                    self?.onReceive(playCommand: command)
                }
            }
            .store(in: &cancellables)

        $currentSession
            .map { session -> AnyPublisher<PlaystateRequest, Never> in
                session?.serverSocketManager.playstateCommands ?? Combine.Empty<PlaystateRequest, Never>().eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] command in
                Task { @MainActor in
                    self?.onReceive(playstateCommand: command)
                }
            }
            .store(in: &cancellables)

        $currentSession
            .map { session -> AnyPublisher<GeneralCommand, Never> in
                session?.serverSocketManager.generalCommands ?? Combine.Empty<GeneralCommand, Never>().eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] command in
                Task { @MainActor in
                    self?.onReceive(generalCommand: command)
                }
            }
            .store(in: &cancellables)
        #endif

        #if os(tvOS)
        // Starkfin: signing out or switching profile empties the PlayNext/PlayLast queue.
        $currentSession
            .removeDuplicates { $0 === $1 }
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.starkfinPlayQueue.clear()
                }
            }
            .store(in: &cancellables)
        #endif
    }

    #if os(tvOS)
    /// Starkfin: upstream's pipeline for one kind of socket command, with the arrival session carried along
    /// the hop to the main actor (review N4).
    private func starkfinObserveCommands<Command>(
        _ commands: @escaping (ServerSocketManager) -> AnyPublisher<Command, Never>,
        handle: @escaping @MainActor (UserSessionManager, Command) -> Void
    ) {
        $currentSession
            .map { session -> AnyPublisher<(UserSession, Command), Never> in
                guard let session else { return Combine.Empty().eraseToAnyPublisher() }

                return commands(session.serverSocketManager)
                    .map { (session, $0) }
                    .eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] session, command in
                Task { @MainActor in
                    guard let self else { return }

                    guard self.currentSession === session else {
                        self.logger.warning("Dropped a socket command that arrived for another session")
                        return
                    }

                    handle(self, command)
                }
            }
            .store(in: &cancellables)
    }
    #endif

    @MainActor
    private func onReceive(playCommand: PlayRequest) {
        #if os(tvOS)
        // Starkfin: only a signed-in profile has a socket, so nothing arrives on Who's Watching. Home Assistant
        // starts playback with a `play` deep link, which signs its profile in first, rather than `PlayNow`.
        #endif
        guard let currentSession else { return }

        #if os(tvOS)
        // Starkfin: the sidebar's Who's Watching keeps this session signed in, so a phone's play still arrives there: it
        // waits behind that profile tile's PIN checks, then plays; PlayNext and PlayLast do nothing (NER-1032).
        if StarkfinWhosWatchingRemote.shared.takesPlay(
            command: playCommand.playCommand?.rawValue,
            userSession: currentSession,
            replay: { [weak self] in self?.onReceive(playCommand: playCommand) }
        ) {
            return
        }
        #endif

        switch playCommand.playCommand {
        case .playNow, .none:
            let itemIDs = playCommand.itemIDs ?? []
            guard let itemID = itemIDs[safe: playCommand.startIndex ?? 0] ?? itemIDs.first else {
                #if os(tvOS)
                // Starkfin: the server leaves out items this profile can't see, so a forbidden item arrives as none.
                logger.warning("PlayNow had no item this profile can play")
                #endif
                return
            }

            // Starkfin (Apple TV and iOS): until this Play's player is up, a track change from the phone is held for
            // it, never applied to a title that's still playing (track selection spec, rule 5; QA item 9).
            StarkfinRemoteTrackHold.shared.expectPlay(itemID: itemID)

            #if os(tvOS)
            // Starkfin: the ids after the start one follow it in the order sent, so a phone's Shuffle (which the
            // server sends as a PlayNow of a shuffled list) and "play all" play in their order (NER-995).
            if itemIDs.count > 1 {
                starkfinPlayNow(
                    itemIDs: itemIDs,
                    startIndex: playCommand.startIndex,
                    mediaSourceID: playCommand.mediaSourceID,
                    startPositionTicks: playCommand.startPositionTicks,
                    audioStreamIndex: playCommand.audioStreamIndex,
                    subtitleStreamIndex: playCommand.subtitleStreamIndex,
                    userSession: currentSession
                )
                return
            }
            #endif

            // Starkfin (Apple TV and iOS): the phone's tracks, for the first item only (NER-996, track selection
            // spec rule 5).
            playItem(
                id: itemID,
                mediaSourceID: playCommand.mediaSourceID,
                startPositionTicks: playCommand.startPositionTicks,
                audioStreamIndex: playCommand.audioStreamIndex,
                subtitleStreamIndex: playCommand.subtitleStreamIndex,
                userSession: currentSession
            )

        case .playNext:
            #if os(tvOS)
            // Starkfin: a real queue in front of the episode queue (StarkfinPlayQueue), not next track.
            starkfinQueue(itemIDs: playCommand.itemIDs ?? [], command: .playNext, userSession: currentSession)
            #else
            onReceive(playstateCommand: .init(command: .nextTrack, controllingUserID: playCommand.controllingUserID))
            #endif

        case .playLast:
            #if os(tvOS)
            // Starkfin: appends to the queue (StarkfinPlayQueue), rather than going to the previous track.
            starkfinQueue(itemIDs: playCommand.itemIDs ?? [], command: .playLast, userSession: currentSession)
            #else
            onReceive(playstateCommand: .init(command: .previousTrack, controllingUserID: playCommand.controllingUserID))
            #endif

        case .playInstantMix:
            // TODO: Implement instant mix
            return

        case .playShuffle:
            // TODO: Implement shuffle playback
            return
        }
    }

    @MainActor
    private func onReceive(playstateCommand: PlaystateRequest) {
        #if os(tvOS)
        // Starkfin: nothing plays while the sidebar's Who's Watching shows, so a phone's transport does nothing (NER-1032).
        if let currentSession, StarkfinWhosWatchingRemote.shared.takesPlaystate(userSession: currentSession) {
            return
        }

        // Starkfin: while the slow-line question shows, nothing plays yet: a remote's Stop closes the question (then
        // stops the player below), and its other transport commands are dropped (NER-1028 R6, plan ruling Q11).
        switch QualityQuestionRules.remoteAction(
            command: playstateCommand.command?.rawValue,
            isAsking: StarkfinQualityPrompt.shared.request != nil
        ) {
        case .ignore:
            return
        case .closeQuestion:
            StarkfinQualityPrompt.shared.withdraw()
        case .handle:
            break
        }

        // Starkfin: Stop empties the PlayNext/PlayLast queue, whether or not anything is playing.
        if playstateCommand.command == .stop {
            starkfinPlayQueue.clear()
        }
        #endif

        guard let mediaSession = mediaPlayerManager.currentSession else { return }

        switch playstateCommand.command {
        case .fastForward:
            mediaSession.seek(by: Defaults[.VideoPlayer.jumpForwardInterval].rawValue)

        case .nextTrack:
            #if os(tvOS)
            // Starkfin: the head of the PlayNext/PlayLast queue comes before the next episode.
            if mediaSession.starkfinAdvance(isAutomatic: false) {
                return
            }
            #endif

            guard let nextItem = mediaSession.queue?.nextItem else { return }

            mediaSession.playNewItem(intent: nextItem)

        case .pause:
            mediaSession.setPlaybackRequestStatus(status: .paused)

        case .playPause:
            mediaSession.togglePlayPause()

        case .previousTrack:
            guard let previousItem = mediaSession.queue?.previousItem else { return }

            mediaSession.playNewItem(intent: previousItem)

        case .rewind:
            mediaSession.seek(by: .zero - (Defaults[.VideoPlayer.jumpBackwardInterval].rawValue))

        case .seek:
            guard let ticks = playstateCommand.seekPositionTicks else { return }

            mediaSession.seek(to: .ticks(ticks))

        case .stop:
            mediaSession.stop()

        case .unpause:
            mediaSession.setPlaybackRequestStatus(status: .playing)

        case .none:
            return
        }
    }

    @MainActor
    private func onReceive(generalCommand: GeneralCommand) {
        guard let currentSession else { return }

        #if os(tvOS)
        // Starkfin: while the sidebar's Who's Watching shows, PlayMediaSource and PlayTrailers wait behind that profile
        // tile's PIN checks, a profile switch request keeps its own, and the rest do nothing (NER-1032).
        if StarkfinWhosWatchingRemote.shared.takesGeneral(
            name: generalCommand.name?.rawValue,
            userSession: currentSession,
            replay: { [weak self] in self?.onReceive(generalCommand: generalCommand) }
        ) {
            return
        }
        #endif

        switch generalCommand.name {
        case .setAudioStreamIndex:
            guard let index = generalCommand.arguments?["Index"], let index = Int(index) else { return }

            // Starkfin (Apple TV and iOS): held while the TV is still loading, then applied (track selection spec,
            // rule 5).
            StarkfinRemoteTrackHold.shared.apply(audio: index, to: mediaPlayerManager.currentSession)

        case .setMaxStreamingBitrate:
            guard let bitrate = generalCommand.arguments?["Bitrate"], let bitrate = Int(bitrate) else { return }

            #if os(tvOS)
            // Starkfin: the TV's own Quality path (NER-1028): the nearest ladder step, a reload where it is, remembered
            // for the movie or season, and an answer to the slow-line question when it's up.
            StarkfinRemoteQuality.apply(bitrate: bitrate, to: mediaPlayerManager.currentSession)
            #else
            mediaPlayerManager.currentSession?.setBitrate(bitrate: PlaybackBitrate(for: bitrate))
            #endif

        case .setSubtitleStreamIndex:
            guard let index = generalCommand.arguments?["Index"], let index = Int(index) else { return }

            // Starkfin (Apple TV and iOS): held while the TV is still loading, then applied (track selection spec,
            // rule 5).
            StarkfinRemoteTrackHold.shared.apply(subtitle: index, to: mediaPlayerManager.currentSession)

        case .displayContent:
            guard let itemID = generalCommand.arguments?["ItemId"] else { return }

            routePublisher.send(.item(id: itemID))

        case .playMediaSource:
            guard let itemID = generalCommand.arguments?["ItemId"] else { return }

            playItem(
                id: itemID,
                mediaSourceID: generalCommand.arguments?["MediaSourceId"],
                userSession: currentSession
            )

        case .playTrailers:
            guard let itemID = generalCommand.arguments?["ItemId"] else { return }

            playTrailers(itemID: itemID, userSession: currentSession)

        #if os(tvOS)
        case .sendString:
            // Starkfin: Homestead's texts for a phone's profile switch (NER-1026); any other text is ignored.
            StarkfinTVSwitchCoordinator.shared.receive(generalCommand.arguments, userSession: currentSession)
        #endif

        case .displayMessage:
            // TODO: Implement via Toast
            return

        case .setPlaybackOrder, .setRepeatMode, .setShuffleQueue:
            // TODO: Implement when queue shuffling exists
            return

        case .mute, .setVolume, .toggleMute, .unmute, .volumeDown, .volumeUp:
            // Ignore volume commands since this would be iOS only
            return

        default:
            // Ignore navigation commands
            return
        }
    }

    @MainActor
    private func playItem(
        id: String,
        mediaSourceID: String? = nil,
        startPositionTicks: Int? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        userSession: UserSession
    ) {
        #if os(tvOS)
        // Starkfin: the path `play` deep links take too, where a series plays its next up.
        starkfinPlay(
            itemID: id,
            mediaSourceID: mediaSourceID,
            startPositionTicks: startPositionTicks,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            userSession: userSession
        )
        #else
        Task { @MainActor in
            do {
                let entry = try await userSession.getFullItem(id: id)

                let mediaSource = entry.value?.mediaSources?.first {
                    $0.id == mediaSourceID
                }

                let configuration = with(MediaPlaybackConfiguration()) {
                    $0.selectMediaSource(id: mediaSource?.id)
                    $0.startSeconds = startPositionTicks.map { .ticks($0) }
                    // Starkfin (iOS): the phone's tracks, for this item in the version it meant (NER-996, rule 5).
                    StarkfinPhonePlay.select(
                        in: &$0,
                        item: entry.snapshot,
                        sentItemID: id,
                        sentMediaSourceID: mediaSourceID,
                        audio: audioStreamIndex,
                        subtitle: subtitleStreamIndex
                    )
                }

                // Keep the record alive until the playback intent takes ownership
                guard let intent = withExtendedLifetime(entry, {
                    entry.snapshot.getPlaybackIntent(
                        userSession: userSession,
                        configuration: configuration
                    )
                }) else {
                    // Starkfin (iOS): a track change held for this Play is dropped with it (rule 5).
                    StarkfinRemoteTrackHold.shared.playDropped(itemID: id)
                    return
                }

                // A command fetched for a previous login cannot start playback for the new user.
                guard currentSession === userSession else {
                    // Starkfin (iOS): a track change held for this Play is dropped with it (rule 5).
                    StarkfinRemoteTrackHold.shared.playDropped(itemID: id)
                    return
                }

                // Starkfin (iOS): a phone's pick is a viewer's pick, so it's also the show's (NER-996, rule 4).
                starkfinRememberPhonePicks(
                    for: intent,
                    sentItemID: id,
                    sentMediaSourceID: mediaSourceID,
                    audio: audioStreamIndex,
                    subtitle: subtitleStreamIndex,
                    userSession: userSession
                )

                let action = PlayMediaAction { [routePublisher] route in
                    routePublisher.send(route)
                }

                action(intent: intent)
                // Starkfin (iOS): a track change held for this Play waits for its item (rule 5).
                StarkfinRemoteTrackHold.shared.playStarted(itemID: id, session: mediaPlayerManager.currentSession)
            } catch {
                // Starkfin (iOS): a track change held for this Play is dropped with it (rule 5).
                StarkfinRemoteTrackHold.shared.playDropped(itemID: id)
                logger.error(
                    "Unable to play item from socket command",
                    metadata: ["error": .string(error.localizedDescription)]
                )
            }
        }
        #endif
    }

    @MainActor
    private func playTrailers(itemID: String, userSession: UserSession) {
        Task { @MainActor in
            do {
                let request = Paths.getLocalTrailers(itemID: itemID, userID: userSession.user.id)
                let response = try await userSession.send(request)

                if let trailerID = response.value.first?.id {
                    playItem(id: trailerID, userSession: userSession)
                    return
                }

                let entry = try await userSession.getFullItem(id: itemID)
                guard let urlString = entry.value?.remoteTrailers?.first?.url else { return }

                #if os(tvOS)
                guard let externalURL = ExternalTrailerURL(string: urlString),
                      externalURL.canBeOpened
                else { return }

                await UIApplication.shared.open(externalURL.deepLink)
                #else
                guard let url = URL(string: urlString),
                      UIApplication.shared.canOpenURL(url)
                else { return }

                await UIApplication.shared.open(url)
                #endif
            } catch {
                logger.error(
                    "Unable to play trailers from socket command",
                    metadata: ["error": .string(error.localizedDescription)]
                )
            }
        }
    }
}
