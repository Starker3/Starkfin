//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import Pulse
import StarkfinKit

private let redactedMessage = "<Redacted by Swiftfin>"

extension NetworkLogger {

    static func swiftfin() -> NetworkLogger {
        var configuration = NetworkLogger.Configuration()

        // Starkfin: no sign-in token, password or PIN in Settings > Logs, which every profile can read (NER-951).
        // The lists live in StarkfinKit's `LogRedaction`; `starkfinRedacted()` below also catches names Pulse's
        // exact-case body matching misses, and the error text, which can quote a request's URL.
        configuration.isRegexEnabled = true
        configuration.sensitiveHeaders = [LogRedaction.sensitiveHeaderPattern]
        configuration.sensitiveDataFields = ["AccessToken"]
        configuration.sensitiveQueryItems = LogRedaction.sensitiveQueryItems

        configuration.willHandleEvent = { event -> LoggerStore.Event? in
            // Starkfin: NER-951.
            let event = event.starkfinRedacted()

            if case var LoggerStore.Event.networkTaskCompleted(task) = event {
                guard let url = task.originalRequest.url,
                      let requestBody = task.requestBody
                else {
                    return event
                }

                let pathComponents = url.pathComponents

                if pathComponents.last == "AuthenticateByName",
                   var body = try? JSONDecoder().decode(AuthenticateUserByName.self, from: requestBody)
                {
                    body.pw = redactedMessage
                    task.requestBody = try? JSONEncoder().encode(body)

                    return LoggerStore.Event.networkTaskCompleted(task)
                }

                if pathComponents.last == "Password",
                   var body = try? JSONDecoder().decode(UpdateUserPassword.self, from: requestBody)
                {
                    body.currentPassword = redactedMessage
                    body.currentPw = redactedMessage
                    body.newPw = redactedMessage
                    body.isResetPassword = nil
                    task.requestBody = try? JSONEncoder().encode(body)

                    return LoggerStore.Event.networkTaskCompleted(task)
                }
            }

            return event
        }

        return NetworkLogger(configuration: configuration)
    }
}

// Starkfin: NER-951. Every URL, header, JSON body and error text of a network log entry, through `LogRedaction`.
private extension LoggerStore.Event {

    func starkfinRedacted() -> Self {
        switch self {
        case var .networkTaskCreated(task):
            task.originalRequest = task.originalRequest.starkfinRedacted()
            task.currentRequest = task.currentRequest?.starkfinRedacted()
            return .networkTaskCreated(task)

        case var .networkTaskCompleted(task):
            task.originalRequest = task.originalRequest.starkfinRedacted()
            task.currentRequest = task.currentRequest?.starkfinRedacted()
            task.requestBody = task.requestBody.map { LogRedaction.redactJSONBody($0) ?? $0 }
            task.responseBody = task.responseBody.map { LogRedaction.redactJSONBody($0) ?? $0 }
            if var error = task.error {
                error.debugDescription = LogRedaction.redact(error.debugDescription)
                task.error = error
            }
            return .networkTaskCompleted(task)

        case var .networkTaskProgressUpdated(progress):
            progress.url = progress.url.map(LogRedaction.redactURL)
            return .networkTaskProgressUpdated(progress)

        case var .messageStored(message):
            message.message = LogRedaction.redact(message.message)
            message.metadata = message.metadata?.mapValues(LogRedaction.redact)
            return .messageStored(message)
        }
    }
}

private extension NetworkLogger.Request {

    func starkfinRedacted() -> Self {
        var copy = self
        copy.url = url.map(LogRedaction.redactURL)
        copy.headers = headers.map { headers in
            Dictionary(uniqueKeysWithValues: headers.map { name, value in
                (name, LogRedaction.isSensitiveHeader(name) ? LogRedaction.placeholder : LogRedaction.redact(value))
            })
        }
        return copy
    }
}
