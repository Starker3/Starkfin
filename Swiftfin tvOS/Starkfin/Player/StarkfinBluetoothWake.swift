//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import AVFoundation
import Logging

/// Wakes Bluetooth headphones before a resume (NER-889, `BluetoothResume`): plays silence through its own
/// audio engine, so the headphones' link is back up when mpv's audio starts. mpv itself stops its audio
/// output on pause, which keeps pausing instant.
@MainActor
enum StarkfinBluetoothWake {

    private static let logger = Logger.swiftfin()

    private static let bluetoothPorts: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP]

    /// The current output when it's Bluetooth.
    static var bluetoothOutput: AVAudioSessionPortDescription? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first { bluetoothPorts.contains($0.portType) }
    }

    /// Plays silence for `duration`. Returns early, stopping the silence, when the task is cancelled.
    static func wake(for duration: Duration, pausedFor: Duration) async {
        let output = bluetoothOutput
        let latency = Int(AVAudioSession.sharedInstance().outputLatency * 1000)

        logger.info(
            "Bluetooth resume after \(Int(pausedFor.components.seconds)) s paused: waking \(output?.portName ?? "?") for \(duration), output latency \(latency) ms"
        )

        let engine = AVAudioEngine()
        let silence = makeSilenceNode()

        engine.attach(silence)
        engine.connect(silence, to: engine.mainMixerNode, format: nil)

        do {
            try engine.start()
        } catch {
            logger.warning("Bluetooth wake couldn't start its audio engine: \(error.localizedDescription)")
            return
        }

        try? await Task.sleep(for: duration)
        engine.stop()
    }

    /// Built outside the main actor: the render block runs on the audio thread.
    private nonisolated static func makeSilenceNode() -> AVAudioSourceNode {
        AVAudioSourceNode { isSilence, _, _, audioBufferList in
            isSilence.pointee = false
            for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
                if let data = buffer.mData {
                    memset(data, 0, Int(buffer.mDataByteSize))
                }
            }
            return noErr
        }
    }
}
