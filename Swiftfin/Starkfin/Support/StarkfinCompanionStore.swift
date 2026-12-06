//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import JellyfinAPI
import Logging
import Observation
import StarkfinKit
import SwiftUI

/// The TV companion for the signed-in profile (iOS part 4 spec): the TVs this phone can play on, the TV it's connected
/// to, and what that TV is playing. `StarkfinTabView` owns one per profile and `StarkfinCompanionHost` puts it in the
/// environment; Play (`PlayMediaAction`), the TV button, the TV list, the "Playing on" bar and the remote use it.
///
/// - The connection is remembered by the TV's device id, per profile, so it survives the TV app restarting and this
///   app relaunching while the TV is still listed (spec §1; `CompanionLinkRules.update`, plan ruling P6).
/// - `StarkfinCompanionHost` reads the sessions at `pollSeconds(isAppActive:)`'s pace (plan ruling P5). A failed read
///   changes nothing.
/// - Restricted profiles connect and play like Full ones: the TV applies its own profile's rules (spec §1).
/// - Step B: while Homestead's household remote answers (a household's main account on Homestead 1.0.3), the TVs
///   come from it, the household's other profiles' TVs included, and their commands go through it
///   (`CompanionHouseholdRules`, plan rulings B1–B3). Otherwise everything is step A's.
@MainActor
@Observable
final class StarkfinCompanionStore {

    /// The companion's sheets, shown by `StarkfinCompanionHost`.
    enum Sheet: Identifiable {
        /// The TV list, to connect or disconnect.
        case list
        /// "Play on…": the TV list for one Play, without connecting (spec §1).
        case playOn(PlaybackIntent)
        /// The remote, for the connected TV (spec §2).
        case remote
        /// A refused Play's way out: switch the TV or this phone (NER-1026).
        case switchProfile(CompanionSwitchOffer)
        /// A Play held on the TV's Who's Watching for a PIN: the phone offers it too (NER-1035).
        case heldPlay(HeldPlayPrompt)

        var id: String {
            switch self {
            case .list:
                "list"
            case .playOn:
                "play-on"
            case .remote:
                "remote"
            case .switchProfile:
                "switch-profile"
            case let .heldPlay(prompt):
                "held-play-" + prompt.id
            }
        }
    }

    private static let logger = Logger.swiftfin()
    /// Per profile, `starkfin.companion.tv.<user id>` holds the connected TV's device id and name.
    private static let storageKeyPrefix = "starkfin.companion.tv."
    /// `X-Homestead-Refusal` when the TV's profile can't see the title (plan ruling B6).
    private static let profileLimitsRefusal = "profile-limits"

    /// The TVs this phone can control, from the last read (`CompanionTargets`).
    private(set) var targets: [CompanionSession] = [] {
        didSet { updateShowsBar() }
    }

    /// Whether a read has answered yet; until then the list shows a spinner (plan ruling P8).
    private(set) var hasRead = false
    /// Whether the last read failed. Before any read has answered, the list says so in place of its spinner; reads go
    /// on at the usual pace, and the first that answers shows the TVs.
    private(set) var lastReadFailed = false
    /// The connected TV; `nil` while Play stays on this device.
    private(set) var link: CompanionLink? {
        didSet { updateShowsBar() }
    }

    var sheet: Sheet?
    /// A short note waiting for `StarkfinCompanionHost` to show as a toast (`takeNotice()`).
    private(set) var notice: String?
    /// When the last read answered. A held tap's position runs on to it.
    private(set) var readAt = Date.now
    /// When the last read finished, answered or not. The read pace is judged at it, so the 1 s pace after a Play ends
    /// on time even while reads fail (`readAt` stands still then).
    private(set) var pacedAt = Date.now
    /// After a Play, sessions are read every second until then, so the "Playing on" bar comes promptly.
    private(set) var startingUntil: Date?
    /// The connected TV as the last remote tap left it, kept over reads that haven't caught up (`CompanionHeldTap`).
    private var heldTap: CompanionHeldTap?
    /// The connected TV restarting its stream after a quality, audio or subtitle command (`CompanionReload`, NER-1031).
    private var reload: CompanionReload?
    /// Whether the connected TV is restarting its stream: the remote and the bar keep the title and say "Loading…".
    private(set) var isReloading = false
    /// Whether Homestead's household remote answers for this profile (step B, plan ruling B3). Disconnecting keeps it.
    private(set) var household: CompanionHouseholdAvailability = .unknown

    /// The TV list's empty text names the household while Homestead lists its TVs (plan ruling B7).
    var listsHousehold: Bool {
        household == .available
    }

    /// Profile names for the TV rows: the household's (Homestead's list, as this phone stored it) and this phone's own
    /// profile. Refreshed with every read.
    private(set) var profiles: CompanionProfileNames = .none

    /// After a Play, the look for a held play on the TV's Who's Watching (NER-1035).
    @ObservationIgnored
    private var heldPlayWatch: Task<Void, Never>?

    private let client: StarkfinCompanionClient?
    private let viewer: CompanionViewer?
    private let ownName: String?
    private let storageKey: String?

    init(userSession: UserSession?) {
        let storageKey = userSession.map { Self.storageKeyPrefix + $0.user.id }

        self.client = userSession.map { StarkfinCompanionClient(userSession: $0) }
        self.viewer = userSession.map { CompanionViewer(userID: $0.user.id, deviceID: $0.client.configuration.deviceID) }
        self.storageKey = storageKey
        self.ownName = userSession?.user.username
        self.link = storageKey.flatMap(Self.loadLink(key:))
        self.profiles = makeProfiles()
    }

    /// A TV's title where a person reads it: "Apple TV · Kids".
    func title(of session: CompanionSession) -> String {
        CompanionTargets.title(of: session, profiles: profiles)
    }

    private func makeProfiles() -> CompanionProfileNames {
        var household: [String: String] = [:]
        for record in StarkfinHouseholdStore.records().values {
            for member in (record.main.map { [$0] } ?? []) + record.profiles {
                household[member.id] = member.name
            }
        }
        return CompanionProfileNames(household: household, ownUserID: viewer?.userID, ownName: ownName)
    }

    // MARK: - The connected TV

    /// The connected TV's session, when the last read listed it.
    var connectedSession: CompanionSession? {
        guard let link else { return nil }

        return targets.first { $0.deviceID == link.deviceID }
    }

    /// What the connected TV is playing, for the bar and the remote; `nil` when not connected or nothing plays.
    var remoteState: CompanionRemoteState? {
        connectedSession.flatMap { CompanionRemote.state(for: $0) }
    }

    /// The remote's lower half for the connected TV (NER-1028).
    var remoteRows: [CompanionRemoteRow] {
        connectedSession.map(CompanionRemoteList.rows(for:)) ?? []
    }

    /// The phone's last Quality choice, ticked until the TV reports a transcode (plan ruling Q3).
    private(set) var qualityChoice: CompanionQualityChoice?

    /// The ticked step, or `nil` for none.
    var currentQuality: QualityOption? {
        connectedSession.flatMap { CompanionRemoteList.currentQuality(for: $0, lastChoice: qualityChoice) }
    }

    /// The bar needs iOS 26.1's `tabViewBottomAccessory(isEnabled:)` (plan ruling P10).
    static var canShowBar: Bool {
        if #available(iOS 26.1, *) {
            true
        } else {
            false
        }
    }

    /// Whether the "Playing on" bar shows: connected, and the TV plays something (spec §2).
    ///
    /// Stored, and set only when it changes, because the bar's accessory (`StarkfinPlayingOnAccessory`) reads it: each
    /// time that modifier is re-evaluated, iOS rebuilds the bar, and a tap in progress on the old one is lost. Worked
    /// out from `remoteState`, it was re-evaluated at every read that changed `targets` (about once a second while the
    /// TV plays), so a tap that straddled a read didn't open the remote (NER-993).
    private(set) var showsBar = false

    private func updateShowsBar() {
        let showsBar = Self.canShowBar && remoteState != nil

        if showsBar != self.showsBar {
            self.showsBar = showsBar
        }
    }

    /// "Play on Apple TV" (the short kind, not the profile) in place of a Play button's title while connected (spec §1,
    /// plan ruling P4; owner 21 Nov).
    func playTitle(_ title: String) -> String {
        link.map { CompanionCopy.playOn(name: $0.kind) } ?? title
    }

    /// Every Play goes to this TV from now on, until "This iPhone" is chosen or the TV goes away (spec §1).
    func connect(to session: CompanionSession) {
        let link = CompanionLink(
            deviceID: session.deviceID,
            name: title(of: session),
            kind: CompanionTargets.name(of: session),
            hasBeenSeen: true
        )

        self.link = link
        heldTap = nil
        endReload()
        save(link)
    }

    /// Also ends the fast reads after a Play and any held tap: they were for the TV left.
    func disconnect() {
        link = nil
        startingUntil = nil
        heldTap = nil
        endReload()

        if let storageKey {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }

    // MARK: - Play (spec §1)

    /// The one switch in the play path (`PlayMediaAction`, plan ruling P1): connected, the Play goes to the TV and this
    /// returns `true`; otherwise `false`, and this device plays.
    func playOnConnectedTV(_ intent: PlaybackIntent) -> Bool {
        guard let link else { return false }

        let request = Self.playRequest(for: intent)

        Task {
            await send(request, toDeviceID: link.deviceID, name: link.name, itemName: Self.titleName(of: intent))
        }
        return true
    }

    /// "Play on…" (plan ruling P16): the TV list for one Play. Set on the next turn, so the menu that asked has
    /// started closing and the sheet isn't refused.
    func showPlayOn(_ intent: PlaybackIntent) {
        Task {
            await Task.yield()
            sheet = .playOn(intent)
        }
    }

    /// "Play on…"'s choice: one Play on that TV, without connecting (spec §1).
    func play(_ intent: PlaybackIntent, on session: CompanionSession) {
        let request = Self.playRequest(for: intent)

        Task {
            await send(request, toDeviceID: session.deviceID, name: title(of: session), itemName: Self.titleName(of: intent))
        }
    }

    /// The title's name for the switch sheet: an episode's show (NER-1026, plan ruling I2).
    static func titleName(of intent: PlaybackIntent) -> String {
        CompanionSwitchRules.titleName(isEpisode: intent.item.type == .episode, name: intent.item.name, seriesName: intent.item.seriesName)
    }

    /// What a Play sends (`CompanionPlayRules`, plan rulings P2 and P3): the intent's item, its start, the version
    /// chosen on the page, and tracks chosen before playing.
    static func playRequest(for intent: PlaybackIntent) -> CompanionPlayRequest? {
        let configuration = intent.configuration

        return CompanionPlayRules.request(
            for: CompanionPlayInput(
                itemID: intent.item.id,
                isShuffle: intent.queue is ShuffleMediaPlayerQueue,
                startTicks: configuration.startSeconds?.ticks,
                savedPositionTicks: intent.item.userData?.playbackPositionTicks,
                resumeOffsetTicks: configuration.resumeOffset.ticks,
                mediaSourceID: configuration.mediaSourceID,
                audioStreamIndex: configuration.audioStreamIndex,
                subtitleStreamIndex: configuration.subtitleStreamIndex
            )
        )
    }

    /// Reads the TVs afresh (the TV app may have restarted with a new session id), then sends the Play to the TV's
    /// current session. Not listed by a read that answered: a connection to it ends with the note and nothing plays
    /// (plan ruling P6). The read or the Play failed, or there was nothing to play: "Couldn't reach Living Room" (P15), and
    /// the connection stays.
    /// NER-1026: a title the TV's profile can't see, on another household profile's TV, offers the switch sheet in
    /// place of the toast, unless `offersSwitch` is off (a Play sent again after a switch, plan ruling I1).
    private func send(
        _ request: CompanionPlayRequest?,
        toDeviceID deviceID: String,
        name: String,
        itemName: String,
        offersSwitch: Bool = true
    ) async {
        guard let client else { return }
        guard let request else {
            Self.logger.error("Play on a TV had nothing to play")
            notice = CompanionCopy.unreachable(name: name)
            return
        }

        // A failed read says nothing about the TV, so it never ends the connection.
        guard await refresh() else {
            notice = CompanionCopy.unreachable(name: name)
            return
        }
        guard let session = targets.first(where: { $0.deviceID == deviceID }) else {
            if link?.deviceID == deviceID {
                disconnect()
            }
            notice = CompanionCopy.gone(name: name)
            return
        }

        do {
            try await client.play(request, sessionID: session.id, route: route(for: session))

            // Fast reads only for the connected TV, whose "Playing on" bar they bring promptly; a one-off "Play on…"
            // to another TV has no bar.
            if link?.deviceID == deviceID {
                startingUntil = Date.now.addingTimeInterval(CompanionLinkRules.startingWindow)
            }

            // NER-1035: the TV may hold it on Who's Watching for a PIN, which this phone can offer too.
            watchHeldPlay(on: session, itemName: itemName)
        } catch {
            Self.logger.error("Couldn't play on a TV", metadata: ["error": .string(error.localizedDescription)])
            let refusal = (error as? HomesteadHTTPError)?.refusal

            // NER-1026: the switch sheet, on the next turn, so a "Play on…" list that just closed has gone.
            if offersSwitch, let offer = switchOffer(refusal: refusal, session: session, request: request, itemName: itemName) {
                Task {
                    await Task.yield()
                    sheet = .switchProfile(offer)
                }
                return
            }

            // Homestead refused a title the TV's profile can't see; nothing reached the TV (plan ruling B6).
            notice = refusal == Self.profileLimitsRefusal
                ? CompanionCopy.profileCantPlay(name: name)
                : CompanionCopy.unreachable(name: name)
        }
    }

    private func switchOffer(
        refusal: String?,
        session: CompanionSession,
        request: CompanionPlayRequest,
        itemName: String
    ) -> CompanionSwitchOffer? {
        CompanionSwitchRules.offer(
            refusal: refusal,
            route: route(for: session),
            session: session,
            request: request,
            titleName: itemName,
            tvTitle: title(of: session),
            tvKind: CompanionTargets.name(of: session),
            tvProfileName: profiles.name(forUserID: session.userID),
            phoneProfileName: ownName ?? "",
            device: StarkfinDevice.name
        )
    }

    // MARK: - A Play held on Who's Watching (NER-1035)

    /// After a Play reached the TV: its session's held play, about once a second for up to 6 s (`HeldPlayWatch`). A
    /// request waiting for a PIN opens the sheet; none (a `404`, or a Homestead before 1.0.5) shows nothing. A newer
    /// Play's look replaces this one.
    private func watchHeldPlay(on session: CompanionSession, itemName: String) {
        heldPlayWatch?.cancel()
        guard let household = client?.household else { return }

        heldPlayWatch = Task { [weak self] in
            var watch = HeldPlayWatch(startedAt: .now)

            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HeldPlayWatch.readSeconds))
                guard !Task.isCancelled else { return }

                let sentAt = Date.now
                let answer: HeldPlayReadAnswer
                do {
                    let status = try await household.heldPlay(sessionID: session.id)
                    answer = .request(status)
                } catch {
                    answer = HeldPlayWatch.answer(status: HomesteadClient.status(of: error))
                }
                guard !Task.isCancelled, let self else { return }

                switch watch.read(answer, now: sentAt) {
                case .keepReading:
                    continue
                case .stop:
                    return
                case let .show(status):
                    showHeldPlay(status, session: session, itemName: itemName)
                    return
                }
            }
        }
    }

    private func showHeldPlay(_ status: HeldPlayStatus, session: CompanionSession, itemName: String) {
        // The TV as the last read names it.
        let session = targets.first { $0.deviceID == session.deviceID } ?? session

        // A refused Play's switch sheet keeps its place.
        if case .switchProfile = sheet {
            return
        }

        sheet = .heldPlay(HeldPlayPrompt(
            status,
            sessionID: session.id,
            deviceID: session.deviceID,
            titleName: itemName,
            tvTitle: title(of: session),
            tvKind: CompanionTargets.name(of: session),
            knownProfileName: profiles.name(forUserID: status.profileID ?? session.userID),
            mainName: householdMainName(of: status.profileID ?? session.userID)
        ))
    }

    /// The household main of `profileID` (or `profileID` itself when it's a main), as this phone's records say.
    private func householdMainName(of profileID: String?) -> String? {
        guard let profileID else { return nil }

        for record in StarkfinHouseholdStore.records().values {
            let members = (record.main.map { [$0] } ?? []) + record.profiles
            if members.contains(where: { HouseholdRules.sameID($0.id, profileID) }) {
                return record.main?.name
            }
        }
        return nil
    }

    // MARK: - Reading the sessions

    /// Seconds between reads, or `nil` for none (`CompanionLinkRules.pollSeconds`, plan ruling P5).
    func pollSeconds(isAppActive: Bool) -> Int? {
        CompanionLinkRules.pollSeconds(
            isAppActive: isAppActive,
            isConnected: link != nil,
            isShowingSheet: sheet != nil,
            isShowingBar: showsBar,
            startingUntil: startingUntil,
            now: pacedAt
        )
    }

    /// Reads the TVs once and follows the connected one (`CompanionLinkRules.update`). A failed read changes nothing
    /// but the read pace's clock (`pacedAt`). Returns whether the read answered.
    @discardableResult
    func refresh() async -> Bool {
        guard let client, let viewer else { return false }

        let sessions: [CompanionSession]
        let readViewer: CompanionViewer
        do {
            let answer = try await readSessions(client: client, viewer: viewer)
            sessions = answer.sessions
            readViewer = answer.viewer
        } catch {
            guard !Task.isCancelled else { return false }

            // Once per run of failures: the list reads every second while open.
            if !lastReadFailed {
                // The HTTP status when Homestead answered with one (none for Jellyfin's list or no answer).
                let status = HomesteadClient.status(of: error).map(String.init) ?? "none"
                Self.logger.warning(
                    "Couldn't read the TV sessions",
                    metadata: ["error": .string(error.localizedDescription), "status": .string(status)]
                )
            }
            lastReadFailed = true
            pacedAt = .now
            return false
        }

        lastReadFailed = false
        readAt = .now
        pacedAt = readAt
        targets = CompanionTargets.targets(from: sessions, viewer: readViewer, now: readAt)
        profiles = makeProfiles()
        hasRead = true
        (targets, heldTap) = CompanionRemote.applyingHold(heldTap, to: targets, readAt: readAt)
        let reloaded = CompanionRemote.applyingReload(reload, to: targets, readAt: readAt)
        targets = reloaded.targets
        reload = reloaded.reload
        isReloading = reloaded.isReloading

        guard let link else { return true }

        switch CompanionLinkRules.update(link, targets: targets, profiles: profiles) {
        case let .connected(updated):
            self.link = updated

            if updated.name != link.name || updated.kind != link.kind {
                save(updated)
            }

        case let .ended(notice):
            disconnect()

            if let notice {
                self.notice = notice
            }
        }

        return true
    }

    /// One read of the TVs (step B). While Homestead's household remote answers: its list (this profile's TVs and the
    /// household's other profiles'), with the household as the viewer. Otherwise Jellyfin's own list, as in step A.
    /// A 404, 403 or 400 from Homestead uses Jellyfin's list for this read and isn't asked again for ten minutes; any other
    /// Homestead failure fails the read, which changes nothing (`CompanionHouseholdRules.afterFailure`, plan ruling B3).
    private func readSessions(
        client: StarkfinCompanionClient,
        viewer: CompanionViewer
    ) async throws -> (sessions: [CompanionSession], viewer: CompanionViewer) {
        guard CompanionHouseholdRules.asksHomestead(household, now: .now) else {
            let sessions = try await client.sessions()
            return (sessions, viewer)
        }

        do {
            let sessions = try await client.household.sessions()
            household = .available

            return (sessions, CompanionHouseholdRules.viewer(viewer, householdSessions: sessions))
        } catch {
            let status = HomesteadClient.status(of: error)
            let after = CompanionHouseholdRules.afterFailure(status: status, was: household, now: .now)
            household = after.availability
            guard after.fallsBack else { throw error }

            Self.logger.info(
                "The household remote isn't available here; listing this profile's own TVs",
                metadata: ["status": "\(status ?? 0)"]
            )
            let sessions = try await client.sessions()
            return (sessions, viewer)
        }
    }

    /// Which calls reach this TV (step B): Jellyfin's for this profile's own TVs, Homestead's for another profile's.
    private func route(for session: CompanionSession) -> CompanionRoute {
        guard let viewer else { return .jellyfin }

        return CompanionHouseholdRules.route(for: session, viewer: viewer)
    }

    // MARK: - Remote (spec §2)

    /// Pauses or plays. Shown at once; the next read confirms it (plan ruling P14). Sent as Pause or Unpause, which
    /// the TV also takes while it restarts the stream (`CompanionRemote.playstateCommand`, owner 22 Nov).
    func togglePlayPause() {
        guard let isPaused = connectedSession?.playState.isPaused else { return }

        let sent = PlaystateCommand(rawValue: CompanionRemote.playstateCommand(pausing: !isPaused)) ?? .playPause

        adjustConnectedSession { $0.playState.isPaused = !isPaused }
        command { try await $0.playstate(sent, sessionID: $1, route: $2) }
    }

    /// The slider's seek, on release (spec §2).
    func seek(toTicks ticks: Int) {
        let ticks = max(0, ticks)

        adjustConnectedSession { $0.playState.positionTicks = ticks }
        command { try await $0.playstate(.seek, sessionID: $1, seekPositionTicks: ticks, route: $2) }
    }

    /// Back 10 s or forward 30 s, sent as a seek: Starkfin-other ignores Rewind and FastForward (plan ruling P12).
    func skip(bySeconds seconds: Int) {
        guard let state = remoteState else { return }

        seek(toTicks: CompanionRemote.seekTarget(fromTicks: state.positionTicks, bySeconds: seconds, runtimeTicks: state.runtimeTicks))
    }

    /// Previous, next and Stop end the title a tap was held for.
    func previous() {
        heldTap = nil
        command { try await $0.playstate(.previousTrack, sessionID: $1, route: $2) }
    }

    func next() {
        heldTap = nil
        command { try await $0.playstate(.nextTrack, sessionID: $1, route: $2) }
    }

    /// Stops the TV's playback; the connection stays for the next Play (spec §2).
    func stop() {
        heldTap = nil
        endReload()
        command { try await $0.playstate(.stop, sessionID: $1, route: $2) }
    }

    func selectAudio(index: Int) {
        adjustConnectedSession { $0.playState.audioStreamIndex = index }
        startReload()
        command(onFailure: { [weak self] in self?.endReload() }) {
            try await $0.general(.setAudioStreamIndex, arguments: ["Index": String(index)], sessionID: $1, route: $2)
        }
    }

    /// -1 turns subtitles off.
    func selectSubtitles(index: Int) {
        adjustConnectedSession { $0.playState.subtitleStreamIndex = index }
        startReload()
        command(onFailure: { [weak self] in self?.endReload() }) {
            try await $0.general(.setSubtitleStreamIndex, arguments: ["Index": String(index)], sessionID: $1, route: $2)
        }
    }

    /// 0–100, for TVs that take `SetVolume`.
    func setVolume(_ level: Int) {
        let level = min(100, max(0, level))

        adjustConnectedSession { $0.playState.volumeLevel = level }
        command { try await $0.general(.setVolume, arguments: ["Volume": String(level)], sessionID: $1, route: $2) }
    }

    func toggleMute() {
        guard let isMuted = connectedSession?.playState.isMuted else { return }

        adjustConnectedSession { $0.playState.isMuted = !isMuted }
        command { try await $0.general(isMuted ? .unmute : .mute, sessionID: $1, route: $2) }
    }

    /// The TV's Quality (NER-1028): `SetMaxStreamingBitrate` with the step's bitrate, Original as upstream's
    /// "Maximum" (plan ruling Q2). The TV reloads where it is and remembers it.
    func selectQuality(_ option: QualityOption) {
        guard let session = connectedSession, let item = session.nowPlaying else { return }

        let previous = qualityChoice
        let choice = CompanionQualityChoice(
            deviceID: session.deviceID,
            itemID: item.itemID,
            optionID: option.id,
            bitrateAtPick: session.videoTranscodeBitrate
        )
        qualityChoice = choice

        let bitrate = String(CompanionRemoteList.bitrate(for: option))
        startReload()
        command(onFailure: { [weak self] in
            self?.endReload()
            // Not sent: the tick goes back (unless a newer pick replaced this one).
            if self?.qualityChoice == choice {
                self?.qualityChoice = previous
            }
        }) { try await $0.general(.setMaxStreamingBitrate, arguments: ["Bitrate": bitrate], sessionID: $1, route: $2) }
    }

    /// A stream-changing command was sent: until the TV reports the item again, a read with nothing playing keeps the
    /// title with "Loading…" (NER-1031). The remote keeps the TV's last state until such a read: many track changes
    /// happen in place, with no restart (coordinator, owner 22 Nov).
    private func startReload() {
        guard let session = connectedSession else { return }

        reload = CompanionRemote.reload(for: session, now: .now)
        if reload == nil {
            isReloading = false
        }
    }

    private func endReload() {
        reload = nil
        isReloading = false
    }

    /// Changes the connected TV's last-read state at once, so a tap shows before the next read confirms it, and holds
    /// the change over reads that haven't caught up (`CompanionRemote.heldTap`, `applyingHold`).
    private func adjustConnectedSession(_ change: (inout CompanionSession) -> Void) {
        guard let link, let index = targets.firstIndex(where: { $0.deviceID == link.deviceID }) else { return }

        let read = targets[index]
        var tapped = read
        change(&tapped)

        let hold = CompanionRemote.heldTap(read: read, tapped: tapped, readAt: readAt, now: .now)
        targets[index] = hold.session
        heldTap = hold
    }

    /// Sends a command to the connected TV's session. Failed: "Couldn't reach Living Room", not retried, and the connection
    /// stays (plan ruling P15).
    private func command(
        onFailure: (@MainActor () -> Void)? = nil,
        _ operation: @escaping @MainActor (StarkfinCompanionClient, String, CompanionRoute) async throws -> Void
    ) {
        guard let client, let session = connectedSession else { return }

        let name = title(of: session)
        let via = route(for: session)

        Task {
            do {
                try await operation(client, session.id, via)
            } catch {
                Self.logger.error("A remote command didn't reach the TV", metadata: ["error": .string(error.localizedDescription)])
                // The tap didn't happen: the next read shows the TV as it is.
                heldTap = nil
                onFailure?()
                notice = CompanionCopy.unreachable(name: name)
            }
        }
    }

    // MARK: - The TV profile switch (NER-1026)

    /// This phone's profile, the household's main account: the profile a TV is asked to switch to.
    var phoneUserID: String? {
        viewer?.userID
    }

    /// Homestead's household remote, for the switch routes.
    var householdClient: StarkfinHouseholdRemoteClient? {
        client?.household
    }

    /// Whether the last read listed the TV signed in to this phone's profile.
    func isOnPhoneProfile(deviceID: String) -> Bool {
        guard let viewer, let userID = targets.first(where: { $0.deviceID == deviceID })?.userID else { return false }

        return HouseholdRules.sameID(userID, viewer.userID)
    }

    /// The refused Play again, exactly as it was asked, once the TV is on this phone's profile (plan ruling I6). A
    /// second refusal is the usual toast.
    func retry(_ offer: CompanionSwitchOffer) {
        let name = targets.first { $0.deviceID == offer.deviceID }.map(title(of:)) ?? offer.tvTitle

        Task {
            await send(offer.request, toDeviceID: offer.deviceID, name: name, itemName: offer.titleName, offersSwitch: false)
        }
    }

    /// A note for the toast, from the switch sheet's work.
    func post(_ notice: String) {
        self.notice = notice
    }

    /// Keeps the connection to a TV when this phone switches to `userID` ("Switch this phone", plan ruling I8): that
    /// profile's store starts connected to it. Stored under the id as given and as Jellyfin writes it (no dashes, lower
    /// case), since Homestead and Jellyfin may write the same id either way. Returns what those keys held before, for
    /// `restoreConnection(_:)` when the switch doesn't happen.
    static func carryConnection(deviceID: String, name: String, kind: String, toUserID userID: String) -> CarriedConnection {
        let value = ["deviceID": deviceID, "name": name, "kind": kind]
        let jellyfinID = userID.replacing("-", with: "").lowercased()
        let keys = Set([userID, jellyfinID]).map { storageKeyPrefix + $0 }

        let carried = CarriedConnection(previous: keys.map { ($0, UserDefaults.standard.dictionary(forKey: $0)) })
        for key in keys {
            UserDefaults.standard.set(value, forKey: key)
        }
        return carried
    }

    /// Puts back the profile's own saved TV after a "Switch this phone" that didn't happen (cancelled or failed).
    static func restoreConnection(_ carried: CarriedConnection) {
        for (key, previous) in carried.previous {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    /// What `carryConnection` replaced: each key and its earlier value, `nil` when it held none.
    struct CarriedConnection {
        fileprivate let previous: [(key: String, value: [String: Any]?)]
    }

    // MARK: - Notes

    /// The waiting note, once: `StarkfinCompanionHost` shows it as a toast.
    func takeNotice() -> String? {
        let notice = notice
        self.notice = nil
        return notice
    }

    // MARK: - Storage

    private func save(_ link: CompanionLink) {
        guard let storageKey else { return }

        UserDefaults.standard.set(["deviceID": link.deviceID, "name": link.name, "kind": link.kind], forKey: storageKey)
    }

    private static func loadLink(key: String) -> CompanionLink? {
        guard let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: String],
              let deviceID = stored["deviceID"],
              let name = stored["name"]
        else { return nil }

        return CompanionLink(deviceID: deviceID, name: name, kind: stored["kind"])
    }
}

extension EnvironmentValues {

    /// The signed-in profile's TV companion (`StarkfinCompanionHost`); `nil` outside the tabs.
    @Entry
    var starkfinCompanion: StarkfinCompanionStore? = nil
}
