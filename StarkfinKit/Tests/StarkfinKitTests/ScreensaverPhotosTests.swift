//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import CryptoKit
import Foundation
@testable import StarkfinKit
import Testing

struct ScreensaverPhotosTests {

    private let key = Curve25519.Signing.PrivateKey()

    private func sha(_ c: Character) -> String {
        String(repeating: c, count: 64)
    }

    private func photo(
        id: String = "a-1",
        sha1080: String? = nil,
        sha2160: String? = nil,
        clock: String? = "top-left",
        caption: String? = "bottom-right",
        with1080: Bool = true
    ) -> [String: Any] {
        var sizes: [String: Any] = [:]
        if with1080 {
            sizes["1080"] = ["sha256": sha1080 ?? sha("a"), "bytes": 10]
        }
        if let sha2160 {
            sizes["2160"] = ["sha256": sha2160, "bytes": 20]
        }
        var p: [String: Any] = [
            "id": id, "place": "P", "credit": "C", "licence": "L", "licenceUrl": "u", "sourceUrl": "s",
            "sizes": sizes,
            "extra": "ignored",
        ]
        if let clock {
            p["clock"] = clock
        }
        if let caption {
            p["caption"] = caption
        }
        return p
    }

    private func json(_ photos: [[String: Any]], version: Int = 1) -> Data {
        try! JSONSerialization.data(withJSONObject: ["version": version, "photos": photos], options: [.sortedKeys])
    }

    private func parse(_ data: Data, signedWith signer: Curve25519.Signing.PrivateKey? = nil) -> ScreensaverPhotoList? {
        let s = signer ?? key
        let sig = try! s.signature(for: data)
        return ScreensaverPhotos.parse(data: data, signature: sig, publicKey: key.publicKey)
    }

    @Test
    func `good list parses`() {
        let list = parse(json([photo(sha2160: sha("b")), photo(id: "b-2", clock: nil, caption: nil)]))
        #expect(list?.photos.count == 2)
        #expect(list?.photos[0].clock == .topLeft)
        #expect(list?.photos[1].caption == nil)
    }

    @Test
    func `wrong key rejected`() {
        #expect(parse(json([photo()]), signedWith: Curve25519.Signing.PrivateKey()) == nil)
    }

    @Test
    func `flipped byte rejected`() throws {
        var data = json([photo()])
        let sig = try key.signature(for: data)
        data[data.count / 2] ^= 1
        #expect(ScreensaverPhotos.parse(data: data, signature: sig, publicKey: key.publicKey) == nil)
    }

    @Test
    func `invalid entries rejected`() {
        #expect(parse(json([photo(id: "Bad_ID")])) == nil)
        #expect(parse(json([photo(id: "")])) == nil)
        #expect(parse(json([photo(id: String(repeating: "a", count: 65))])) == nil)
        #expect(parse(json([photo(sha1080: "xyz")])) == nil)
        #expect(parse(json([photo(sha1080: sha("A"))])) == nil)
        #expect(parse(json([photo(sha2160: "short")])) == nil)
        #expect(parse(json([photo(sha2160: sha("b"), with1080: false)])) == nil)
        #expect(parse(json([photo(clock: "bottom-left")])) == nil)
        #expect(parse(json([photo(caption: "top-left")])) == nil)
        #expect(parse(json([photo(clock: "middle")])) == nil)
        #expect(parse(json([photo()], version: 2)) == nil)
        #expect(parse(json([photo(), photo()])) == nil)
        #expect(parse(Data("nope".utf8)) == nil)
    }

    @Test
    func `one bad photo rejects whole list`() {
        #expect(parse(json([photo(), photo(id: "BAD")])) == nil)
    }

    @Test
    func `missing required field rejected`() {
        var p = photo()
        p.removeValue(forKey: "place")
        #expect(parse(json([p])) == nil)
    }

    @Test
    func `real key is valid`() throws {
        let raw = try #require(Data(base64Encoded: ScreensaverPhotos.publicKeyBase64))
        #expect(raw.count == 32)
        _ = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    @Test
    func `real list verifies`() throws {
        let dir = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let data = try Data(contentsOf: dir.appendingPathComponent("photos.json"))
        let sig = try Data(contentsOf: dir.appendingPathComponent("photos.sig"))
        let raw = try #require(Data(base64Encoded: ScreensaverPhotos.publicKeyBase64))
        let pub = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
        let list = ScreensaverPhotos.parse(data: data, signature: sig, publicKey: pub)
        #expect(list?.version == 1)
        #expect(list?.photos.count == 47)
    }

    private var planList: ScreensaverPhotoList {
        parse(json([
            photo(id: "one", sha1080: sha("1"), sha2160: sha("a")),
            photo(id: "two", sha1080: sha("2"), sha2160: sha("b")),
            photo(id: "three", sha1080: sha("3"), sha2160: sha("c")),
            photo(id: "small", sha1080: sha("4")),
        ]))!
    }

    @Test
    func `sync plan fetches missing 2160 in order and removes stale`() {
        let plan = ScreensaverPhotos.syncPlan(list: planList, have: [sha("b"), sha("9"), sha("1")])
        #expect(plan.fetch.map(\.sha256) == [sha("a"), sha("c")])
        #expect(Set(plan.remove) == [sha("9")])
    }

    @Test
    func `showable keeps only held 2160`() {
        let shown = ScreensaverPhotos.showable(list: planList, have: [sha("c"), sha("a"), sha("4")])
        #expect(shown.map(\.id) == ["one", "three"])
    }

    @Test
    func `sha 256 hex`() {
        #expect(ScreensaverPhotos.sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test
    func backoff() {
        #expect(ScreensaverPhotos.backoff(failures: 0) == 0)
        #expect(ScreensaverPhotos.backoff(failures: 1) == 60)
        #expect(ScreensaverPhotos.backoff(failures: 2) == 120)
        #expect(ScreensaverPhotos.backoff(failures: 7) == 3600)
        #expect(ScreensaverPhotos.backoff(failures: 20) == 3600)
        #expect(ScreensaverPhotos.backoff(failures: 200) == 3600)
        #expect(ScreensaverPhotos.firstSync == 120)
        #expect(ScreensaverPhotos.syncEvery == 86400)
    }
}
