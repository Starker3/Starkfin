//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

#if DEBUG
import Foundation
import Logging
import StarkfinKit

/// QA only (part 3 spec R9, §7 option A; plan ruling P2). With `-StarkfinQASeerrStub YES`, every call to the Jellyfin
/// Enhanced Seerr proxy (`…/JellyfinEnhanced/jellyseerr/…`) is answered on the device from `StarkfinSeerrQAFixtures`,
/// and never sent: no request reaches a real Seerr. A request is checked with StarkfinKit's rules, accepted as
/// "Pending approval" and kept in memory until the app quits. Jellyfin's own calls are untouched. Release builds don't
/// contain this file's code.
///
/// Launch arguments:
/// - `-StarkfinQASeerrStub YES`: turns the stub on.
/// - `-StarkfinQASeerrUser off|error`: `user-status` says Seerr is off for this user, or answers 500 (the check stays
///   pending and is asked again on the next activation). Otherwise Seerr is on, for Seerr user 1.
/// - `-StarkfinQASeerrLoadStatus <code>`: every other GET answers this HTTP status (e.g. 500).
/// - `-StarkfinQASeerrRequestStatus <code>`: every request (POST) answers this HTTP status (e.g. 403).
/// - `-StarkfinQASeerrDelay <seconds>`: each answer waits this long (0.4 s otherwise), so spinners and "Requesting…"
///   can be seen.
/// - `-StarkfinQASeerrFixtures screens`: App Store screenshots. The stub starts from `StarkfinSeerrQAScreenFixtures`
///   (made-up titles only) instead of the QA fixtures, and answers every TMDB picture itself, from the folder given by
///   `-StarkfinQASeerrImageDir <path>` (a 404 for a file it doesn't have, or with no folder): nothing reaches TMDB.
enum StarkfinSeerrQAStub {

    static let proxyPath = "/JellyfinEnhanced/jellyseerr/"

    /// `tv/{id}` for a show the stub doesn't know answers this show; a series with no TMDB id uses it
    /// (`StarkfinRequestMoreButton.tmdbID(of:)`).
    static let standInSeriesTMDBID = 990_001

    /// TMDB's picture host (`TMDBImage.baseURL`), answered from `imageDirectory` with the screenshot fixtures.
    static let tmdbImageHost = "image.tmdb.org"

    static var isOn: Bool {
        UserDefaults.standard.bool(forKey: "StarkfinQASeerrStub")
    }

    static var delay: TimeInterval {
        UserDefaults.standard.object(forKey: "StarkfinQASeerrDelay") == nil
            ? 0.4
            : UserDefaults.standard.double(forKey: "StarkfinQASeerrDelay")
    }

    /// `-StarkfinQASeerrFixtures screens`: the App Store screenshot titles.
    static var usesScreenFixtures: Bool {
        UserDefaults.standard.string(forKey: "StarkfinQASeerrFixtures") == "screens"
    }

    /// `-StarkfinQASeerrImageDir <path>`: the screenshot titles' pictures, named as their poster and backdrop paths.
    static var imageDirectory: String? {
        UserDefaults.standard.string(forKey: "StarkfinQASeerrImageDir")
    }

    /// Called first thing at launch (`SwiftfinApp.init`), before any session is made: every `JellyfinClient`'s
    /// session copies `.swiftfin`, so it carries the stub.
    static func installIfAsked() {
        guard isOn else { return }

        let configuration = URLSessionConfiguration.swiftfin
        configuration.protocolClasses = [StarkfinSeerrQAProtocol.self] + (configuration.protocolClasses ?? [])
        Logger.swiftfin().notice("QA: the Seerr stub answers every Seerr call; nothing reaches Seerr")
    }
}

/// QA only: answers the proxy's Seerr paths from `StarkfinSeerrQAStore`, and with the screenshot fixtures TMDB's
/// pictures from `StarkfinSeerrQAStub.imageDirectory`. Every other request goes out as usual.
final class StarkfinSeerrQAProtocol: URLProtocol {

    /// Set by `stopLoading`, on the loading thread; checked there before answering.
    private var isStopped = false

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.path.contains(StarkfinSeerrQAStub.proxyPath) == true || isScreenImage(request)
    }

    private static func isScreenImage(_ request: URLRequest) -> Bool {
        StarkfinSeerrQAStub.usesScreenFixtures && request.url?.host == StarkfinSeerrQAStub.tmdbImageHost
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let request = self.request
        let body = Self.bodyData(of: request)
        // URL loading expects its client to be called on the thread that started the load.
        let runLoop: CFRunLoop = CFRunLoopGetCurrent()
        let isImage = Self.isScreenImage(request)

        DispatchQueue.global().asyncAfter(deadline: .now() + (isImage ? 0 : StarkfinSeerrQAStub.delay)) { [weak self] in
            let reply = isImage
                ? StarkfinSeerrQAStore.image(for: request.url)
                : StarkfinSeerrQAStore.shared.reply(method: request.httpMethod ?? "GET", url: request.url, body: body)

            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                self?.answer(reply)
            }
            CFRunLoopWakeUp(runLoop)
        }
    }

    override func stopLoading() {
        isStopped = true
    }

    private func answer(_ reply: StarkfinSeerrQAStore.Reply) {
        guard !isStopped,
              let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: reply.status,
                  httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type": reply.contentType]
              )
        else { return }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// A data task's body arrives as a stream inside a protocol.
    private static func bodyData(of request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }

        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }

            data.append(buffer, count: count)
        }
        return data
    }
}

/// QA only: the canned Seerr. Titles and requests start from `StarkfinSeerrQAFixtures`; requests made in the app are
/// added. Called from URL loading threads, so everything is behind one lock.
final class StarkfinSeerrQAStore: @unchecked Sendable {

    struct Reply {
        let status: Int
        let body: Data
        var contentType = "application/json"

        static let notFound = Reply(status: 404, body: Data())

        static func json(_ object: Any, status: Int = 200) -> Reply {
            Reply(status: status, body: StarkfinSeerrQAStore.json(object))
        }
    }

    static let shared = StarkfinSeerrQAStore()

    private let lock = NSLock()
    private let userID = 1
    /// The fixtures' titles in their order, for search results.
    private let order: [String]
    private let discover: [String: [String]]
    private var titles: [String: StarkfinSeerrQATitle]
    private var requests: [StarkfinSeerrQARequest]
    private var nextRequestID = 100

    private init() {
        let screens = StarkfinSeerrQAStub.usesScreenFixtures
        let fixtures = screens ? StarkfinSeerrQAScreenFixtures.titles : StarkfinSeerrQAFixtures.titles

        order = fixtures.map(\.key)
        discover = screens ? StarkfinSeerrQAScreenFixtures.discover : StarkfinSeerrQAFixtures.discover
        titles = Dictionary(uniqueKeysWithValues: fixtures.map { ($0.key, $0) })
        requests = screens ? StarkfinSeerrQAScreenFixtures.requests : StarkfinSeerrQAFixtures.requests
    }

    /// A screenshot title's picture: the file in `imageDirectory` named as the URL's last path component.
    static func image(for url: URL?) -> Reply {
        guard let directory = StarkfinSeerrQAStub.imageDirectory,
              let name = url?.lastPathComponent,
              !name.isEmpty, name != "/",
              let data = FileManager.default.contents(atPath: (directory as NSString).appendingPathComponent(name))
        else { return .notFound }

        let type = name.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
        return Reply(status: 200, body: data, contentType: type)
    }

    func reply(method: String, url: URL?, body: Data?) -> Reply {
        lock.lock()
        defer { lock.unlock() }

        guard let url, let range = url.path.range(of: StarkfinSeerrQAStub.proxyPath) else { return .notFound }

        let path = String(url.path[range.upperBound...])
        let parts = path.split(separator: "/").map(String.init)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let defaults = UserDefaults.standard

        if path == "user-status" {
            switch defaults.string(forKey: "StarkfinQASeerrUser") {
            case "off":
                return .json(["active": false])
            case "error":
                return Reply(status: 500, body: Data())
            default:
                return .json(["active": true, "userFound": true, "jellyseerrUserId": String(userID)])
            }
        }

        if method == "POST" {
            guard path == "request" else { return .notFound }

            let forced = defaults.integer(forKey: "StarkfinQASeerrRequestStatus")
            if forced != 0 {
                return .json(["message": "QA: forced \(forced)"], status: forced)
            }
            return createRequest(body)
        }

        let forced = defaults.integer(forKey: "StarkfinQASeerrLoadStatus")
        if forced != 0 {
            return Reply(status: forced, body: Data())
        }

        if parts == ["search"] {
            let term = (query.first { $0.name == "query" }?.value ?? "").lowercased()
            let matches = order
                .compactMap { titles[$0] }
                .filter { !term.isEmpty && $0.name.lowercased().contains(term) }

            return .json(["page": 1, "totalPages": 1, "totalResults": matches.count, "results": matches.map { card(of: $0) }])
        }

        if parts.first == "discover", let keys = discover[path] {
            let results = keys.compactMap { titles[$0] }.map { card(of: $0) }

            return .json(["page": 1, "totalPages": 1, "totalResults": results.count, "results": results])
        }

        if parts.count == 2, ["movie", "tv"].contains(parts[0]), let id = Int(parts[1]) {
            guard let title = resolve(type: parts[0], id: id) else { return .notFound }

            return .json(details(of: title, id: id))
        }

        if parts == ["request"] {
            let take = Int(query.first { $0.name == "take" }?.value ?? "") ?? 20
            let skip = Int(query.first { $0.name == "skip" }?.value ?? "") ?? 0
            let newest = requests.sorted { $0.createdAt > $1.createdAt }

            return .json([
                "pageInfo": ["pages": 1, "pageSize": take, "results": newest.count, "page": 1],
                "results": newest.dropFirst(skip).prefix(take).map(requestJSON),
            ])
        }

        return .notFound
    }

    // MARK: - Requests

    /// `POST request`, checked as Seerr would with StarkfinKit's rules: a show's seasons must still be open (otherwise
    /// a 202 with no request, as Seerr answers), a movie must be requestable (otherwise 409).
    private func createRequest(_ body: Data?) -> Reply {
        guard let body,
              let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let type = object["mediaType"] as? String,
              let mediaID = object["mediaId"] as? Int,
              var title = resolve(type: type, id: mediaID),
              let current = decodedDetails(of: title)
        else { return .json(["message": "QA: unknown title"], status: 400) }

        var seasons: [Int] = []

        if type == "tv" {
            let open = SeerrRequestRules.requestableSeasons(details: current)
            if object["seasons"] as? String == "all" {
                seasons = open
            } else if let numbers = object["seasons"] as? [Int] {
                seasons = numbers.filter(open.contains)
            }
            guard !seasons.isEmpty else { return .json(["message": "No seasons available to request"], status: 202) }

            for number in seasons {
                title.seasonStatuses[number] = SeerrMediaStatus.pending.rawValue
            }
        } else {
            guard SeerrRequestRules.options(mediaType: .movie, details: current).canRequest else {
                return .json(["message": "QA: already requested"], status: 409)
            }
        }

        if [nil, SeerrMediaStatus.unknown.rawValue, SeerrMediaStatus.deleted.rawValue].contains(title.mediaStatus) {
            title.mediaStatus = SeerrMediaStatus.pending.rawValue
        }
        titles[title.key] = title

        let request = StarkfinSeerrQARequest(
            id: nextRequestID,
            status: SeerrRequestStatus.pending.rawValue,
            type: type,
            tmdbID: title.id,
            seasons: seasons,
            userID: userID,
            createdAt: Self.now()
        )
        nextRequestID += 1
        requests.append(request)

        return .json(requestJSON(request), status: 201)
    }

    // MARK: - Shapes (as `SeerrFixtures`)

    /// A known title, or the stand-in for a show the stub doesn't know (plan ruling P2).
    private func resolve(type: String, id: Int) -> StarkfinSeerrQATitle? {
        titles["\(type)-\(id)"] ?? (type == "tv" ? titles["tv-\(StarkfinSeerrQAStub.standInSeriesTMDBID)"] : nil)
    }

    /// A search result or Discover card.
    private func card(of title: StarkfinSeerrQATitle, id: Int? = nil) -> [String: Any] {
        var card: [String: Any] = ["id": id ?? title.id, "mediaType": title.type]
        card[title.type == "movie" ? "title" : "name"] = title.name
        card["overview"] = title.overview
        card["posterPath"] = title.posterPath
        card["backdropPath"] = title.backdropPath
        card[title.type == "movie" ? "releaseDate" : "firstAirDate"] = title.date
        card["voteAverage"] = title.voteAverage
        if title.type == "movie" {
            card["adult"] = title.adult
        }
        card["mediaInfo"] = mediaInfo(of: title, includesRequests: false)
        return card
    }

    /// `movie/{id}` or `tv/{id}`. `id` is the id asked for, so the stand-in answers with it.
    private func details(of title: StarkfinSeerrQATitle, id: Int) -> [String: Any] {
        var details = card(of: title, id: id)
        details["genres"] = [Any]()

        if title.type == "movie" {
            details["runtime"] = title.runtime
            if let rating = title.rating {
                details["releases"] = ["results": [["iso_3166_1": rating.country, "release_dates": [["certification": rating.label]]]]]
            }
        } else {
            let numbers = title.seasons.keys.sorted()
            details["numberOfSeasons"] = numbers.count(where: { $0 > 0 })
            details["seasons"] = numbers.map { number in
                ["seasonNumber": number, "name": number == 0 ? "Specials" : "Season \(number)", "episodeCount": title.seasons[number] ?? 0]
            }
            if let rating = title.rating {
                details["contentRatings"] = ["results": [["iso_3166_1": rating.country, "rating": rating.label]]]
            }
        }

        details["mediaInfo"] = mediaInfo(of: title, includesRequests: true)
        return details
    }

    /// `nil` for a title Seerr has never seen, as Seerr leaves `mediaInfo` out then.
    private func mediaInfo(of title: StarkfinSeerrQATitle, includesRequests: Bool) -> [String: Any]? {
        let titleRequests = requests.filter { $0.type == title.type && $0.tmdbID == title.id }
        guard title.mediaStatus != nil || !title.seasonStatuses.isEmpty || !titleRequests.isEmpty else { return nil }

        var info: [String: Any] = [
            "tmdbId": title.id,
            "status": title.mediaStatus ?? SeerrMediaStatus.unknown.rawValue,
            "seasons": title.seasonStatuses.keys.sorted().map { ["seasonNumber": $0, "status": title.seasonStatuses[$0] ?? 1] },
        ]
        if includesRequests {
            info["requests"] = titleRequests.map(requestJSON)
        }
        return info
    }

    private func requestJSON(_ request: StarkfinSeerrQARequest) -> [String: Any] {
        let status = titles["\(request.type)-\(request.tmdbID)"]?.mediaStatus ?? SeerrMediaStatus.unknown.rawValue

        return [
            "id": request.id,
            "status": request.status,
            "type": request.type,
            "is4k": false,
            "createdAt": request.createdAt,
            "seasons": request.seasons.map { ["seasonNumber": $0, "status": request.status] },
            "requestedBy": ["id": request.userID],
            "media": ["tmdbId": request.tmdbID, "mediaType": request.type, "status": status],
        ]
    }

    private func decodedDetails(of title: StarkfinSeerrQATitle) -> SeerrMediaDetails? {
        try? SeerrJSON.decode(SeerrMediaDetails.self, from: Self.json(details(of: title, id: title.id)))
    }

    fileprivate static func json(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    private static func now() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: .now)
    }
}
#endif
