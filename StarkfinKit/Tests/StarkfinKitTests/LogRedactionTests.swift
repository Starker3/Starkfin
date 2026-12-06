//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import Foundation
import StarkfinKit
import Testing

struct LogRedactionTests {

    private let token = "0123456789abcdef0123456789abcdef"

    // MARK: - Messages

    @Test
    func `the socket URL's ApiKey is hidden (NER-951)`() {
        // Upstream logs "Socket connected" with the socket URL, which carries the sign-in token.
        let text = "ws://server.example:8096/socket?ApiKey=\(token)&deviceId=abc"

        let redacted = LogRedaction.redact(text)

        #expect(!redacted.contains(token))
        #expect(redacted == "ws://server.example:8096/socket?ApiKey=\(LogRedaction.placeholder)&deviceId=abc")
    }

    @Test
    func `api_key, access_token and token query items are hidden`() {
        for name in ["api_key", "API_KEY", "apikey", "access_token", "token", "Token"] {
            let redacted = LogRedaction.redact("https://server.example/Items/1/Images/Primary?\(name)=\(token)&tag=x")

            #expect(!redacted.contains(token), "\(name)")
            #expect(redacted.hasSuffix("&tag=x"), "\(name)")
        }
    }

    @Test
    func `the token in a Jellyfin authorization header is hidden`() {
        let header = #"MediaBrowser Client="Starkfin", Device="Apple TV", DeviceId="dev", Version="1.0", Token="\#(token)""#

        let redacted = LogRedaction.redact(header)

        #expect(!redacted.contains(token))
        #expect(redacted.contains(#"Token="\#(LogRedaction.placeholder)""#))
        #expect(redacted.contains(#"DeviceId="dev""#))
    }

    @Test
    func `a bearer token is hidden`() {
        #expect(LogRedaction.redact("Authorization: Bearer \(token)") == "Authorization: Bearer \(LogRedaction.placeholder)")
    }

    @Test
    func `JSON fields in a message are hidden whatever their case`() {
        let text = #"{"AccessToken":"\#(token)","ServerId":"s1","pin":"1234","Pw":"hunter2","activeProfileToken":"\#(token)"}"#

        let redacted = LogRedaction.redact(text)

        #expect(!redacted.contains(token))
        #expect(!redacted.contains("1234"))
        #expect(!redacted.contains("hunter2"))
        #expect(redacted.contains(#""ServerId":"s1""#))
    }

    @Test
    func `a PIN in Swift's description of a request is hidden`() {
        let text = #"HomesteadPinRequest(profileId: "p1", pin: Optional("482913"))"#

        let redacted = LogRedaction.redact(text)

        #expect(!redacted.contains("482913"))
        #expect(redacted.contains(#"profileId: "p1""#))
    }

    @Test
    func `a quoted value is hidden in full, spaces and commas included`() {
        let text = #"{"Pw": "correct horse, battery staple", "Name": "qa"} Token="a b c""#

        let redacted = LogRedaction.redact(text)

        #expect(redacted == #"{"Pw": "<private>", "Name": "qa"} Token="<private>""#)
    }

    @Test
    func `a body that can't be written back is replaced, never stored as it was`() throws {
        struct Unwritable: Error {}

        let body = Data(#"{"AccessToken":"secret-token"}"#.utf8)
        let redacted = try #require(LogRedaction.redactJSONBody(body) { _ in throw Unwritable() })

        #expect(String(decoding: redacted, as: UTF8.self) == LogRedaction.placeholder)
    }

    @Test
    func `words that only start like a secret are left alone`() {
        let text = "pinKind=TVOnly hasPin: true requiresPin=false tokenCount=3 PIN checks: 2"

        #expect(LogRedaction.redact(text) == text)
    }

    @Test
    func `a message with nothing secret is unchanged`() {
        let text = "Request more seasons: TMDB 1234 has 2 season(s) left to request"

        #expect(LogRedaction.redact(text) == text)
    }

    // MARK: - Network log entries

    @Test
    func `sensitive JSON body fields are hidden at any depth and in any case`() throws {
        let body = #"""
        {"User":{"Name":"qa"},"AccessToken":"\#(token)","SessionInfo":{"Id":"x"},
         "Items":[{"AccessToken":"\#(token)","AppName":"app"}],"Secret":"s3cret","masterPin":"9999","Pw":"pw1"}
        """#

        let redacted = try #require(LogRedaction.redactJSONBody(Data(body.utf8)))
        let text = String(decoding: redacted, as: UTF8.self)

        #expect(!text.contains(token))
        #expect(!text.contains("s3cret"))
        #expect(!text.contains("9999"))
        #expect(!text.contains("pw1"))
        #expect(text.contains("\"AppName\":\"app\""))
        #expect(text.contains("\"Name\":\"qa\""))
    }

    @Test
    func `a body without a sensitive field is returned as nil, meaning unchanged`() {
        #expect(LogRedaction.redactJSONBody(Data(#"{"Name":"qa","Items":[1,2]}"#.utf8)) == nil)
        #expect(LogRedaction.redactJSONBody(Data("not json".utf8)) == nil)
    }

    @Test
    func `a URL's sensitive query items are hidden whatever their case`() throws {
        let url = try #require(URL(string: "https://server.example/socket?ApiKey=\(token)&deviceId=d&api_key=\(token)"))

        let redacted = LogRedaction.redactURL(url)

        #expect(!redacted.absoluteString.contains(token))
        #expect(redacted.absoluteString.contains("deviceId=d"))
    }

    @Test
    func `a URL with nothing secret is returned unchanged`() throws {
        let url = try #require(URL(string: "https://server.example/Users/1/Items?ParentId=2"))

        #expect(LogRedaction.redactURL(url) == url)
    }

    @Test
    func `sign-in headers are sensitive, other headers aren't`() {
        for name in ["Authorization", "authorization", "X-Emby-Authorization", "X-Emby-Token", "X-MediaBrowser-Token", "x-api-key"] {
            #expect(LogRedaction.isSensitiveHeader(name), "\(name)")
        }

        for name in ["Content-Type", "Accept", "X-Homestead-Refusal"] {
            #expect(!LogRedaction.isSensitiveHeader(name), "\(name)")
        }
    }

    @Test
    func `Pulse's query item list is every sensitive name, lowercase, as Pulse lowercases names before matching`() {
        #expect(LogRedaction.sensitiveQueryItems.allSatisfy { $0 == $0.lowercased() })
        #expect(LogRedaction.sensitiveQueryItems == LogRedaction.sensitiveNames)
        for name in ["apikey", "api_key", "pw", "password", "pin", "x-emby-token"] {
            #expect(LogRedaction.sensitiveQueryItems.contains(name), "\(name)")
        }
    }

    // MARK: - Stores from older builds

    @Test
    func `a store from before the redaction is cleared once`() {
        #expect(LogRedaction.shouldClearStore(clearedVersion: nil))
        #expect(LogRedaction.shouldClearStore(clearedVersion: 0))
        #expect(!LogRedaction.shouldClearStore(clearedVersion: LogRedaction.storeVersion))
        #expect(!LogRedaction.shouldClearStore(clearedVersion: LogRedaction.storeVersion + 1))
    }
}
