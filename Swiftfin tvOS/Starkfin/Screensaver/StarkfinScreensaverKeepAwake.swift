//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import AVFoundation
import UIKit

/// Keeps tvOS's own screensaver away by showing a tiny black video, one frame a second, in a 1-point layer in the
/// window's top-left corner (NER-933), as the black clip it replaced did. It's kept in front of everything in the
/// window, Starkfin's own screensaver included, so it's always drawn.
///
/// tvOS counts its screensaver delay again from when video playback stops, so Aerials starts after the Apple TV's
/// own delay once this stops. Holding `isIdleTimerDisabled` and letting go doesn't do that: tvOS skips Aerials until
/// the next press (tested on the living room TV, 12 Nov).
///
/// The frames go straight to a sample-buffer layer with its own clock, the way mpv shows a film, not through an
/// `AVPlayer`. tvOS works out Play or Pause for other devices from whether the app is playing, not from Now Playing's
/// rate, and the looping `AVPlayer` this used kept playing through a paused film, so the iPhone's lock screen showed
/// Pause instead of Play (NER-955).
@MainActor
final class StarkfinScreensaverKeepAwake {

    static let shared = StarkfinScreensaverKeepAwake()

    private var layer: AVSampleBufferDisplayLayer?
    private var view: UIView?

    var isHolding: Bool {
        layer != nil
    }

    private init() {}

    func set(_ hold: Bool) {
        if hold {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        // A window change (a new scene) moves the layer to the new key window, and a failed renderer (after a media
        // services reset) is rebuilt; the controller's 5 s tick calls this again while it holds.
        if let layer, let view, let window = view.window, window == UIApplication.shared.keyWindow,
           layer.sampleBufferRenderer.status != .failed
        {
            // A cover presented since (Starkfin's screensaver, the player) sits above it: bring it back in front, so
            // the layer stays drawn and keeps holding.
            if window.subviews.last !== view {
                window.bringSubviewToFront(view)
            }
            return
        }
        stop()

        let layer = AVSampleBufferDisplayLayer()
        guard let window = UIApplication.shared.keyWindow,
              let feeder = BlackFrameFeeder(renderer: layer.sampleBufferRenderer),
              let timebase = Self.runningTimebase()
        else { return }

        layer.preventsDisplaySleepDuringVideoPlayback = true
        layer.controlTimebase = timebase

        let view = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.isUserInteractionEnabled = false
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        window.addSubview(view)

        self.layer = layer
        self.view = view
        feeder.start()
    }

    private func stop() {
        guard let layer else { return }

        layer.sampleBufferRenderer.stopRequestingMediaData()
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        if let timebase = layer.controlTimebase {
            CMTimebaseSetRate(timebase, rate: 0)
        }
        view?.removeFromSuperview()
        self.layer = nil
        view = nil
    }

    /// A clock that starts at zero and runs at normal speed.
    private static func runningTimebase() -> CMTimebase? {
        var timebase: CMTimebase?
        guard CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        ) == noErr, let timebase else { return nil }

        CMTimebaseSetTime(timebase, time: .zero)
        CMTimebaseSetRate(timebase, rate: 1)
        return timebase
    }
}

/// Queues one small opaque black image for every second, stamped with a new time each time, for as long as the
/// renderer asks. `next` is only touched on `queue`, which is serial.
private final class BlackFrameFeeder: @unchecked Sendable {

    private let renderer: AVSampleBufferVideoRenderer
    private let image: CVPixelBuffer
    private let format: CMVideoFormatDescription
    private let queue = DispatchQueue(label: "starkfin.keep-awake")
    private var next: Int64 = 0

    init?(renderer: AVSampleBufferVideoRenderer) {
        var image: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        guard CVPixelBufferCreate(kCFAllocatorDefault, 16, 16, kCVPixelFormatType_32BGRA, attributes, &image) == kCVReturnSuccess,
              let image
        else { return nil }

        // BGRA: black, with full alpha.
        CVPixelBufferLockBaseAddress(image, [])
        if let base = CVPixelBufferGetBaseAddress(image) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(image)
            for row in 0 ..< CVPixelBufferGetHeight(image) {
                let pixels = (base + row * bytesPerRow).assumingMemoryBound(to: UInt32.self)
                for column in 0 ..< CVPixelBufferGetWidth(image) {
                    pixels[column] = UInt32(0xFF00_0000).littleEndian
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(image, [])

        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: image,
            formatDescriptionOut: &format
        ) == noErr, let format else { return nil }

        self.renderer = renderer
        self.image = image
        self.format = format
    }

    func start() {
        renderer.requestMediaDataWhenReady(on: queue) { [self] in
            while renderer.status != .failed, renderer.isReadyForMoreMediaData {
                guard let frame = frame(at: CMTime(value: next, timescale: 1)) else {
                    renderer.stopRequestingMediaData()
                    return
                }

                renderer.enqueue(frame)
                next += 1
            }

            // A failed renderer asks no more; the next `start()` rebuilds it.
            if renderer.status == .failed {
                renderer.stopRequestingMediaData()
            }
        }
    }

    private func frame(at time: CMTime) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 1), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var frame: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: image,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &frame
        ) == noErr else { return nil }

        return frame
    }
}
