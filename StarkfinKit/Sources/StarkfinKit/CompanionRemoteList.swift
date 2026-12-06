//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// A row in the remote's lower half (NER-1028 spec §1), in this order. Show on TV was dropped (owner, R5).
public enum CompanionRemoteRow: Hashable, Sendable, CaseIterable {
    case audio
    case subtitles
    case quality
    /// The volume slider.
    case volume
    /// The mute switch.
    case mute
}

/// The phone's last Quality choice, ticked for that title on that TV until the TV reports a transcode (plan ruling Q3).
public struct CompanionQualityChoice: Equatable, Sendable {

    public var deviceID: String
    public var itemID: String
    /// A `QualityOption.id`.
    public var optionID: String
    /// The transcode bitrate the TV reported when the phone picked (`nil`: none). The pick holds until the TV reports
    /// a different one, so an old report doesn't move the tick back (NER-1028 review).
    public var bitrateAtPick: Int?

    public init(deviceID: String, itemID: String, optionID: String, bitrateAtPick: Int? = nil) {
        self.deviceID = deviceID
        self.itemID = itemID
        self.optionID = optionID
        self.bitrateAtPick = bitrateAtPick
    }
}

/// The remote's lower half (NER-1028; plan rulings Q1–Q5).
public enum CompanionRemoteList {

    /// The TV's own Quality chips: Original, then the steps (plan ruling Q1).
    public static let qualityOptions = QualityLadder.options

    /// Audio and Subtitles as `CompanionRemote.buttons` decides them; Quality for anything but live TV on a TV that
    /// takes `SetMaxStreamingBitrate`, playing or paused (a title paused at its start while the TV's speed check asks
    /// has it, plan ruling Q7); Volume and Mute for a TV that takes `SetVolume`. Nothing while the TV plays nothing.
    public static func rows(for session: CompanionSession) -> [CompanionRemoteRow] {
        guard let item = session.nowPlaying else { return [] }

        let buttons = CompanionRemote.buttons(for: session)
        var rows: [CompanionRemoteRow] = []

        if buttons.contains(.audio) {
            rows.append(.audio)
        }
        if buttons.contains(.subtitles) {
            rows.append(.subtitles)
        }
        if !item.isLive, session.supportedCommands.contains("SetMaxStreamingBitrate") {
            rows.append(.quality)
        }
        if buttons.contains(.volume) {
            rows += [.volume, .mute]
        }
        return rows
    }

    /// The ticked step (plan ruling Q3): from the TV's transcode, the smallest step at or above its bitrate (Original
    /// above the top step); else the phone's last choice for this title on this TV; else none.
    public static func currentQuality(for session: CompanionSession, lastChoice: CompanionQualityChoice?) -> QualityOption? {
        guard let item = session.nowPlaying else { return nil }

        // A pick holds while the TV still reports what it did at pick time; a changed report means the TV took it.
        if let lastChoice, lastChoice.deviceID == session.deviceID, lastChoice.itemID == item.itemID,
           session.videoTranscodeBitrate == lastChoice.bitrateAtPick
        {
            return QualityLadder.option(id: lastChoice.optionID)
        }

        if let bitrate = session.videoTranscodeBitrate, bitrate > 0 {
            let steps = qualityOptions.filter { !$0.isOriginal }
            return steps.last { ($0.maxBitrate ?? 0) >= bitrate } ?? QualityLadder.original
        }

        guard let lastChoice, lastChoice.deviceID == session.deviceID, lastChoice.itemID == item.itemID else { return nil }

        return QualityLadder.option(id: lastChoice.optionID)
    }

    /// What `SetMaxStreamingBitrate` sends for a step: its own bitrate, and upstream's "Maximum" for Original (plan
    /// ruling Q2).
    public static func bitrate(for option: QualityOption) -> Int {
        option.maxBitrate ?? QualityLadder.originalBitrateFloor
    }
}

public extension QualityLadder {

    /// A remote's `SetMaxStreamingBitrate` as a step (plan ruling Q2): upstream's "Maximum" or more is Original;
    /// otherwise the highest step at or below it, and the lowest step below that.
    static func option(forRemoteBitrate bitrate: Int) -> QualityOption {
        bitrate >= originalBitrateFloor ? original : suggestion(forMeasuredBitrate: bitrate)
    }
}

public extension CompanionCopy {

    static let audio = "Audio"
    static let subtitles = "Subtitles"
    static let quality = "Quality"
    static let volume = "Volume"
    static let mute = "Mute"
}
