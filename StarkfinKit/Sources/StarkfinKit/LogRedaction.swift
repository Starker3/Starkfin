//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation

/// Keeps sign-in tokens, API keys, passwords and PINs out of the on-device log (Settings > Logs), which every
/// profile can open and which can be copied off the device (NER-951). A token there is a full sign-in until the
/// session is revoked.
///
/// Two writers reach the log: swift-log messages (with their metadata) and Pulse's network log. Messages go through
/// `redact(_:)`; network entries go through Pulse's own lists (`sensitiveQueryItems`, `sensitiveHeaderPattern`) plus
/// `redactURL(_:)` and `redactJSONBody(_:)`, which match names in any case where Pulse matches body fields exactly.
public enum LogRedaction {

    /// What a hidden value is replaced with.
    public static let placeholder = "<private>"

    /// Bumped when the rules here start hiding something an older build logged, so stores from before are cleared once.
    public static let storeVersion = 1

    /// Names (lowercased) of values that never reach the log, in JSON bodies and in `name=value` or `name: value`
    /// text. Jellyfin answers in PascalCase and Homestead takes camelCase, so matching ignores case.
    public static let sensitiveNames: Set<String> = [
        // Sign-ins: Jellyfin's AuthenticationResult and API keys list, Homestead's /switch, the socket URL.
        "accesstoken", "access_token", "activeprofiletoken", "token", "apikey", "api_key",
        "x-emby-token", "x-mediabrowser-token",
        // Passwords: AuthenticateUserByName, UpdateUserPassword, CreateUserByName.
        "pw", "password", "currentpw", "newpw", "currentpassword", "newpassword",
        // Quick Connect's secret signs the device in.
        "secret",
        // PINs: Homestead's requests and Jellyfin's forgot-password PIN.
        "pin", "masterpin", "newpin", "profilepin",
    ]

    /// Pulse's `sensitiveQueryItems`. Pulse lowercases a query item's name before it looks it up, so these are
    /// lowercase.
    public static let sensitiveQueryItems: Set<String> = sensitiveNames

    /// Pulse's `sensitiveHeaders` pattern (with `isRegexEnabled`). Pulse 5.2.3 drops its case-insensitive option for
    /// these patterns, so the pattern carries `(?i)` itself.
    public static let sensitiveHeaderPattern = "(?i)^(Authorization|X-Emby-Authorization|X-Emby-Token|X-MediaBrowser-Token|X-Api-Key)$"

    /// Whether a request or response header's value is hidden.
    public static func isSensitiveHeader(_ name: String) -> Bool {
        name.range(of: sensitiveHeaderPattern, options: .regularExpression) != nil
    }

    /// Whether a stored log written under `clearedVersion` (`nil`: never cleared) must be cleared.
    public static func shouldClearStore(clearedVersion: Int?) -> Bool {
        (clearedVersion ?? 0) < storeVersion
    }

    // MARK: - Messages

    // `name=value`, `name: value`, `"name":"value"`, `name="value"` and `name: Optional("value")`, where `name` is a
    // whole word (not the tail of a longer name, and not followed by more letters, so `pinKind` and `hasPin` stay).
    private static let sensitiveKey: String = {
        let names = sensitiveNames
            .sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")

        return #"(?<![A-Za-z0-9_-])(?:"# + names + #")"?\s*[:=]\s*(?:Optional\()?"#
    }()

    // A quoted value, up to its closing quote: spaces, commas and all.
    // The pattern is a constant built from the list above.
    // swiftlint:disable:next force_try
    private static let quotedValuePattern = try! NSRegularExpression(
        pattern: "(" + sensitiveKey + #"")[^"]*(")"#,
        options: [.caseInsensitive]
    )

    // An unquoted value, up to the next separator.
    // swiftlint:disable:next force_try
    private static let keyValuePattern = try! NSRegularExpression(
        pattern: "(" + sensitiveKey + #")(?!")([^"&\s,;})\]]+)"#,
        options: [.caseInsensitive]
    )

    // swiftlint:disable:next force_try
    private static let bearerPattern = try! NSRegularExpression(pattern: #"(?i)\b(Bearer\s+)([A-Za-z0-9._~+/=-]+)"#)

    /// `text` with every sensitive value replaced by `placeholder`. Unchanged when there's nothing to hide.
    public static func redact(_ text: String) -> String {
        var result = text

        let hidden = NSRegularExpression.escapedTemplate(for: placeholder)
        for (expression, template) in [
            (quotedValuePattern, "$1" + hidden + "$2"),
            (keyValuePattern, "$1" + hidden),
            (bearerPattern, "$1" + hidden),
        ] {
            let range = NSRange(result.startIndex ..< result.endIndex, in: result)

            guard expression.firstMatch(in: result, range: range) != nil else { continue }

            result = expression.stringByReplacingMatches(in: result, range: range, withTemplate: template)
        }

        return result
    }

    // MARK: - Network log entries

    /// `url` with the values of sensitive query items (any case) replaced. Unchanged when it has none.
    public static func redactURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems,
              items.contains(where: { sensitiveNames.contains($0.name.lowercased()) })
        else {
            return url
        }

        components.queryItems = items.map { item in
            sensitiveNames.contains(item.name.lowercased()) ? URLQueryItem(name: item.name, value: placeholder) : item
        }

        return components.url ?? url
    }

    /// A JSON body with sensitive fields (any case, at any depth) replaced; `nil` when it isn't JSON or has none,
    /// so the caller keeps the body as it was. A body with sensitive fields that can't be written back becomes
    /// `placeholder` alone, so it's never stored as it was.
    public static func redactJSONBody(
        _ data: Data,
        serialize: (Any) throws -> Data = { try JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed]) }
    ) -> Data? {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }

        var changed = false
        let redacted = redactJSONValue(json, changed: &changed)

        guard changed else { return nil }

        return (try? serialize(redacted)) ?? Data(placeholder.utf8)
    }

    private static func redactJSONValue(_ value: Any, changed: inout Bool) -> Any {
        switch value {
        case var object as [String: Any]:
            for (key, child) in object {
                if sensitiveNames.contains(key.lowercased()) {
                    object[key] = placeholder
                    changed = true
                } else {
                    object[key] = redactJSONValue(child, changed: &changed)
                }
            }
            return object

        case let array as [Any]:
            return array.map { redactJSONValue($0, changed: &changed) }

        default:
            return value
        }
    }
}
