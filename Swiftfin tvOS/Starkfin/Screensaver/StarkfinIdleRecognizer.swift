//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Notes every remote press and touch-surface touch for the screensaver's idle check (NER-933).
///
/// It sits on the app's window and never recognises: it stays `.possible` until its press or touch
/// sequence ends, then fails. So it never cancels, delays or blocks what the press or touch does.
final class StarkfinIdleRecognizer: UIGestureRecognizer {

    enum Event {
        /// A press or touch began, a touch moved, or an analogue press changed.
        case activity
        /// The press or touch sequence ended. `began` is when its first press or touch began.
        case ended(began: Date)
    }

    private static let allPressTypes: [UIPress.PressType] = [
        .upArrow, .downArrow, .leftArrow, .rightArrow,
        .select, .menu, .playPause,
        .pageUp, .pageDown,
        .tvRemoteOneTwoThree, .tvRemoteFourColors,
    ]

    private let onEvent: (Event) -> Void
    private var began: Date?

    init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedPressTypes = Self.allPressTypes.map { NSNumber(value: $0.rawValue) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        begin()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        onEvent(.activity)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        end()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        end()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        begin()
    }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        onEvent(.activity)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        end()
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        end()
    }

    override func reset() {
        super.reset()
        began = nil
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    private func begin() {
        if began == nil {
            began = Date()
        }
        onEvent(.activity)
    }

    private func end() {
        onEvent(.ended(began: began ?? Date()))
        // Failing ends this sequence for the recogniser; UIKit then resets it for the next one.
        state = .failed
    }
}
