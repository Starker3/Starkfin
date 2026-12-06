//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import CryptoKit
import Foundation
import StarkfinKit
import UIKit

/// The Landscapes photos kept on the Apple TV (NER-933): `Caches/StarkfinScreensaver/` holding `list.json`,
/// `list.sig` (the last list that verified) and `objects/<sha256>` (the 2160 files).
///
/// File names come only from fingerprints that match `^[0-9a-f]{64}$`, never from ids or URLs. Every write goes
/// to `incoming/` first and is then moved into place, so `objects/` and the list only ever hold complete files.
/// tvOS may clear Caches when space runs low; the next sync downloads the set again.
actor StarkfinPhotoStore {

    enum SaveResult {
        case saved
        /// The bytes don't match the fingerprint: nothing was written.
        case mismatch
        /// The disk is full: nothing was kept.
        case noSpace
    }

    enum StoreError: Error {
        case unsafeName
    }

    static let shared = StarkfinPhotoStore()

    /// The release signing key: the photo list is signed with the same key as Starkfin-other's update lists.
    static let publicKey: Curve25519.Signing.PublicKey? = Data(base64Encoded: ScreensaverPhotos.publicKeyBase64)
        .flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }

    static let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("StarkfinScreensaver", isDirectory: true)

    private static let objects = root.appendingPathComponent("objects", isDirectory: true)
    private static let incoming = root.appendingPathComponent("incoming", isDirectory: true)
    private static let listFile = root.appendingPathComponent("list.json")
    private static let signatureFile = root.appendingPathComponent("list.sig")

    private let fileManager = FileManager.default

    /// A SHA-256 fingerprint in lower-case hex: the only thing that ever becomes a file name here.
    nonisolated static func isFingerprint(_ name: String) -> Bool {
        name.utf8.count == 64 && name.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }

    /// The stored 2160 file for a fingerprint, or nil for anything that isn't one.
    nonisolated static func objectURL(_ sha: String) -> URL? {
        isFingerprint(sha) ? objects.appendingPathComponent(sha, isDirectory: false) : nil
    }

    /// Checks the signature over the exact bytes, then the list's shape. nil on any failure.
    nonisolated static func verify(data: Data, signature: Data) -> ScreensaverPhotoList? {
        guard let publicKey else { return nil }

        return ScreensaverPhotos.parse(data: data, signature: signature, publicKey: publicKey)
    }

    // MARK: - The list

    /// The cached list, verified again on every read. nil when there is none or it no longer verifies.
    func cachedList() -> ScreensaverPhotoList? {
        guard let data = try? Data(contentsOf: Self.listFile),
              let signature = try? Data(contentsOf: Self.signatureFile)
        else { return nil }

        return Self.verify(data: data, signature: signature)
    }

    /// Keeps a list that verifies, with its signature. A list that doesn't verify is never written.
    func saveList(data: Data, signature: Data) throws {
        guard Self.verify(data: data, signature: signature) != nil else { return }

        // Unchanged since the last run: nothing to write.
        if (try? Data(contentsOf: Self.listFile)) == data, (try? Data(contentsOf: Self.signatureFile)) == signature {
            return
        }

        try makeFolders()
        try moveIn(data, name: "list.json", to: Self.listFile)
        try moveIn(signature, name: "list.sig", to: Self.signatureFile)
    }

    // MARK: - Objects

    /// The fingerprints of the complete files in `objects/`.
    func have() -> Set<String> {
        let names = (try? fileManager.contentsOfDirectory(atPath: Self.objects.path)) ?? []
        return Set(names.filter(Self.isFingerprint))
    }

    /// Checks the bytes against the fingerprint, then writes them to `incoming/` and moves them into `objects/`.
    func save(_ data: Data, sha: String) throws -> SaveResult {
        guard let destination = Self.objectURL(sha) else { throw StoreError.unsafeName }
        guard ScreensaverPhotos.sha256Hex(data) == sha else { return .mismatch }

        do {
            try makeFolders()
            try moveIn(data, name: sha, to: destination)
            return .saved
        } catch where Self.isNoSpace(error) {
            tidy()
            return .noSpace
        }
    }

    func remove(_ sha: String) throws {
        guard let url = Self.objectURL(sha) else { throw StoreError.unsafeName }
        guard fileManager.fileExists(atPath: url.path) else { return }

        try fileManager.removeItem(at: url)
    }

    /// Deletes writes cut off part-way (`incoming/` is never read).
    func tidy() {
        try? fileManager.removeItem(at: Self.incoming)
    }

    // MARK: - Files

    private func makeFolders() throws {
        try fileManager.createDirectory(at: Self.objects, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: Self.incoming, withIntermediateDirectories: true)
    }

    private func moveIn(_ data: Data, name: String, to destination: URL) throws {
        let temporary = Self.incoming.appendingPathComponent(name, isDirectory: false)
        try? fileManager.removeItem(at: temporary)
        try data.write(to: temporary)
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: destination)
        }
    }

    private static func isNoSpace(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError {
            return true
        }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error {
            return isNoSpace(underlying)
        }
        return false
    }

    // MARK: - Images

    /// Reads and decodes a JPEG off the main thread, so the slideshow's fade doesn't wait for the decode. The
    /// bitmap isn't cached anywhere: the slideshow frees it once the next photo is in.
    nonisolated static func decodeImage(at url: URL) async -> UIImage? {
        await Task.detached(priority: .utility) {
            UIImage(contentsOfFile: url.path)?.preparingForDisplay()
        }.value
    }
}

/// One of the six photos that ship in the app (NER-933), shown by Landscapes until a set is downloaded, with
/// its credit. `BundledPhotos/bundled-photos.json` holds their entries from the signed list, without `sizes`.
struct StarkfinBundledPhoto: Decodable, Identifiable {

    let id: String
    let place: String
    let credit: String
    let licence: String
    let licenceUrl: String
    let sourceUrl: String
    let clock: ScreensaverCorner?
    let caption: ScreensaverCorner?

    /// `<id>.jpg` in the app bundle.
    var file: URL? {
        Bundle.main.url(forResource: id, withExtension: "jpg")
    }

    static let all: [StarkfinBundledPhoto] = {
        guard let url = Bundle.main.url(forResource: "bundled-photos", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([StarkfinBundledPhoto].self, from: data)
        else { return [] }

        return entries.filter { entry in
            entry.id.range(of: "^[a-z0-9-]{1,64}$", options: .regularExpression) != nil && entry.file != nil
        }
    }()
}
