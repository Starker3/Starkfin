//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CoreStore
import FactoryKit
import Logging
import Nuke
import PulseLogHandler
import StarkfinKit
import UIKit

extension SwiftfinApp {

    static func configure() {

        // Starkfin: a log store from a build before NER-951 can hold sign-in tokens; clear it once.
        clearUnredactedLogStore()

        // Logging
        LoggingSystem.bootstrap { label in

            // TODO: have setting for log level
            //       - default info, boolean to go down to trace
            let handlers: [any LogHandler] = [PersistentLogHandler(label: label)]
                #if DEBUG
                    .appending(SwiftfinConsoleHandler())
                #endif

            var multiplexHandler = MultiplexLogHandler(handlers)
            multiplexHandler.logLevel = .trace
            // Starkfin: no token, password or PIN reaches any handler (NER-951).
            return StarkfinRedactingLogHandler(wrapping: multiplexHandler)
        }

        // CoreStore

        CoreStoreDefaults.dataStack = SwiftfinStore.dataStack
        CoreStoreDefaults.logger = SwiftfinCorestoreLogger()

        // Nuke

        ImageCache.shared.costLimit = 1024 * 1024 * 200 // 200 MB
        ImageCache.shared.ttl = 300 // 5 min

        ImageDecoderRegistry.shared.register { context in
            guard let mimeType = context.urlResponse?.mimeType else { return nil }

            return mimeType.contains("svg") ? ImageDecoders.Empty() : nil
        }

        ImagePipeline.shared = .Swiftfin.posters
    }

    // Starkfin: Settings > Logs keeps two weeks of entries, and builds before NER-951 logged sign-in tokens there
    // (the socket URL's `ApiKey`, sign-in responses). Clear the store once per `LogRedaction.storeVersion`.
    private static func clearUnredactedLogStore() {
        let key = "starkfinLogStoreRedactionVersion"
        let defaults = UserDefaults.standard
        let cleared = defaults.object(forKey: key) as? Int

        guard LogRedaction.shouldClearStore(clearedVersion: cleared) else { return }

        LoggerStore.shared.removeAll()
        defaults.set(LogRedaction.storeVersion, forKey: key)
    }
}
