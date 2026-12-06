//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Keeps the player's text subtitles clear of the controls at the bottom of the screen (NER-1084). While the
/// progress bar (and, on the Apple TV, the title line and buttons) shows, subtitles move up so they end a small gap
/// above the controls; when the controls hide they go back down. Subtitles never move down for the controls: if the
/// controls are lower than where subtitles normally rest, they stay where they are.
///
/// All values are points in one coordinate space, with y growing downwards. The "area" is the view the subtitles
/// are laid out in (the player view, which can be shorter than the screen: iPhone portrait).
public enum SubtitleClearance {

    /// While a panel or menu sheet (a supplement) is open, subtitles stay as faint as they were under the player's
    /// dimming before they were drawn above it.
    public static let underPanelOpacity: Double = 0.2

    /// How far up from the area's bottom edge subtitles must stay to clear controls starting at `controlsTopY`, with
    /// `gap` between them. Zero when no controls show (`nil`) or when the controls start below the area.
    public static func bottomClearance(areaMaxY: Double, controlsTopY: Double?, gap: Double) -> Double {
        guard let controlsTopY else { return 0 }

        return max(0, areaMaxY - controlsTopY + gap)
    }

    /// Upstream's resting place for subtitles: 8% of the area's height above its bottom, at least 24 points.
    public static func restingMargin(areaHeight: Double) -> Double {
        max(24, areaHeight * 0.08)
    }

    /// The lowest the bottom of automatically placed subtitles may sit: their usual resting place, or higher when the
    /// controls need it, but never above the top of the area.
    public static func bottomLimit(areaMinY: Double, areaMaxY: Double, clearance: Double) -> Double {
        let resting = areaMaxY - restingMargin(areaHeight: areaMaxY - areaMinY)

        return max(areaMinY, min(resting, areaMaxY - clearance))
    }

    /// How far a cue with its own position (WebVTT) moves up so that it ends at `limit`. Cues already above it stay.
    public static func lift(cueMaxY: Double, limit: Double) -> Double {
        max(0, cueMaxY - limit)
    }
}
