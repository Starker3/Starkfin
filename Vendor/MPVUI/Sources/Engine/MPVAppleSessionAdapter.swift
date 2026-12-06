import Foundation
import MPVCore

// These imports preserve native GPU autolinking without introducing platform
// frameworks into the shared core.
#if canImport(OpenGLES)
import OpenGLES
#endif
#if targetEnvironment(macCatalyst)
import IOKit
#endif

extension MPVSession {

    convenience init(configuration: MPVPlayerConfiguration, sink: @escaping @MainActor @Sendable (MPVEngineEmission) -> Void) {
        var platform = MPVPlatformServices()
        platform.initialOptions = Self.appleInitialOptions
        platform.optionalInitialOptions = { configuration in
            configuration.videoOutput == .sampleBuffer ? [("avfoundation-subtitle-luminance", String(configuration.subtitleLuminance))] : []
        }
        platform.videoOutputName = { $0 == .metal ? "gpu-next" : "avfoundation" }
        platform.lowPowerMode = { ProcessInfo.processInfo.isLowPowerModeEnabled }
        platform.beginSourceAccess = { $0.isFileURL && $0.startAccessingSecurityScopedResource() }
        platform.endSourceAccess = { $0.stopAccessingSecurityScopedResource() }
        platform.codecSupportsHardware = { MPVAppleHardwareProbe.supports($0) }
        self.init(settings: configuration.sessionConfiguration, platform: platform, sink: { emission in
            await sink(emission)
        })
    }

    #if os(tvOS)
    private static let presentationMode = "host"
    #else
    private static let presentationMode = "media"
    #endif

    private static func appleInitialOptions(configuration: MPVSessionConfiguration, target: MPVRenderTarget?, output: MPVVideoOutput) -> [(
        String,
        String
    )] {
        var options: [(String, String)] = [("ao", "avfoundation,")]
        options += configuration.audio.mpvOptions.map { ($0.key, $0.value) }
        options += MPVRenderingOptions.hardwareDecodingOptions(configuration.hardwareDecoding, backend: configuration.videoOutput).map { (
            $0.key,
            $0.value
        ) }
        if configuration.videoOutput == .sampleBuffer {
            options += [
                // Starkfin: host presentation on tvOS, libmpv's own tvOS default. Media mode's clock servo re-anchors
                // and "repeats, skips, or drops frames" (plezy#1776), seen as a skip every few seconds and judder
                // after a pause or sleep (NER-846). Media mode is only needed for iOS picture in picture.
                ("avfoundation-presentation", Self.presentationMode),
                ("avfoundation-native-dovi-profile7", configuration.dolbyVisionPolicy == .strict ? "no" : "p8.1"),
                ("avfoundation-pip-composite-osd", "yes")
            ]
        } else {
            options += [("gpu-api", "vulkan"), ("gpu-context", "moltenvk"), ("target-colorspace-hint", "no")]
            if let target {
                options.append(("external-surface-size", "\(target.drawableWidth)x\(target.drawableHeight)"))
            }
        }
        return options
    }
}

extension MPVMetalLayer: MPVNativeSurfaceOwner {}

extension MPVRenderColorConfiguration {

    var sessionConfiguration: MPVSurfaceColorConfiguration {
        MPVSurfaceColorConfiguration(options: options, pixelFormat: pixelFormat.rawValue, status: status)
    }
}

extension MPVAudioConfiguration {

    var mpvOptions: [String: String] {
        [
            "ao-avfoundation-spatial-audio": spatialization.mpvValue,
            "ao-avfoundation-manage-audio-session": audioSession == .automatic ? "yes" : "no",
            "audio-spdif": dolbyDecoding == .automatic ? "ac3,eac3" : "",
        ]
    }
}
