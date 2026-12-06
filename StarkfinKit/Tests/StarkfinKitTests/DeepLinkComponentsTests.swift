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

struct DeepLinkComponentsTests {

    private let server = "0123456789abcdef0123456789abcdef"
    private let user = "0b5d2f3e9a7c4e1f8d6b2a4c6e8f0a1b"
    private let item = "a1b2c3d4e5f60718293a4b5c6d7e8f90"

    @Test
    func `play parses with the starkfin scheme`() throws {
        let link = try #require(DeepLinkComponents("starkfin://\(server)/\(user)/play/\(item)"))

        #expect(link.serverID == server)
        #expect(link.userID == user)
        #expect(link.kind == .play)
        #expect(link.id == item)
    }

    @Test
    func `every scheme parses every kind`() {
        for scheme in ["starkfin", "swiftfin", "jellyfin"] {
            for kind in [DeepLinkComponents.Kind.item, .library, .play] {
                let link = DeepLinkComponents("\(scheme)://\(server)/\(user)/\(kind.rawValue)/\(item)")

                #expect(link?.kind == kind, "\(scheme) \(kind)")
                #expect(link?.serverID == server, "\(scheme) \(kind)")
                #expect(link?.userID == user, "\(scheme) \(kind)")
                #expect(link?.id == item, "\(scheme) \(kind)")
            }
        }
    }

    @Test
    func `item still parses upstream's way`() {
        let link = DeepLinkComponents("swiftfin://\(server)/\(user)/item/\(item)")

        #expect(link == DeepLinkComponents("swiftfin://\(server)/\(user)/item/\(item)/"))
        #expect(link?.kind == .item)
        #expect(link?.id == item)
    }

    @Test
    func `hyphenated ids parse`() {
        let link = DeepLinkComponents("starkfin://\(server)/0b5d2f3e-9a7c-4e1f/play/a1b2-c3d4")

        #expect(link?.userID == "0b5d2f3e-9a7c-4e1f")
        #expect(link?.id == "a1b2-c3d4")
    }

    @Test
    func `junk is rejected`() {
        let junk = [
            "starkfin://x/y/play/",
            "starkfin://x/y/play",
            "starkfin://\(server)/\(user)/play/\(item)/extra",
            "starkfin://\(server)/\(user)/extra/play/\(item)",
            "starkfin://\(server)/play/\(item)",
            "starkfin://\(server)/\(user)/watch/\(item)",
            "starkfin://\(server)/\(user)/PLAY/\(item)",
            "http://\(server)/\(user)/play/\(item)",
            "starkfinx://\(server)/\(user)/play/\(item)",
            "Starkfin://\(server)/\(user)/play/\(item)",
            "starkfin:/\(server)/\(user)/play/\(item)",
            "starkfin://\(server)/\(user)/play/\(item)?start=0",
            "starkfin://\(server)/\(user)/play/\(item)#t",
            "starkfin://\(server)/\(user)/play/../\(item)",
            " starkfin://\(server)/\(user)/play/\(item)",
            "starkfin://\(server)/\(user)/play/a1b2%2Fc3d4",
            "starkfin://\(server)/\(user)/play/a1b2_c3d4",
            "starkfin://\(server)/\(user)/play/\(item)//",
            "",
        ]

        for string in junk {
            #expect(DeepLinkComponents(string) == nil, "\(string)")
        }
    }
}

/// Review S2: a pending link is only played by the profile it names.
struct PendingDeepLinkTests {

    @Test
    func `belongs to the session for its server and user`() {
        #expect(PendingDeepLink.belongs(linkServerID: "s1", linkUserID: "u1", toServerID: "s1", userID: "u1"))
    }

    @Test
    func `another user, another server or nobody signed in does not own it`() {
        #expect(!PendingDeepLink.belongs(linkServerID: "s1", linkUserID: "u1", toServerID: "s1", userID: "u2"))
        #expect(!PendingDeepLink.belongs(linkServerID: "s1", linkUserID: "u1", toServerID: "s2", userID: "u1"))
        #expect(!PendingDeepLink.belongs(linkServerID: "s1", linkUserID: "u1", toServerID: nil, userID: nil))
    }

    @Test
    func `user ids match however they're formatted (P20)`() {
        #expect(PendingDeepLink.belongs(
            linkServerID: "s1",
            linkUserID: "22222222222222222222222222222222",
            toServerID: "s1",
            userID: "22222222-2222-2222-2222-222222222222"
        ))
        #expect(PendingDeepLink.belongs(
            linkServerID: "s1",
            linkUserID: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            toServerID: "s1",
            userID: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA"
        ))
        #expect(!PendingDeepLink.belongs(
            linkServerID: "s1",
            linkUserID: "22222222222222222222222222222222",
            toServerID: "s1",
            userID: "33333333-3333-3333-3333-333333333333"
        ))
    }
}
