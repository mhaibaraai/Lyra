import Foundation

/// Optional Apple Music official lyrics provider backed by the user's own Keychain-stored
/// media-user-token. Returns official word-synced TTML lyrics and translations when connected,
/// and silently yields to other providers if disconnected or expired.
struct AppleMusic: LyricsProvider {
    static let shared = AppleMusic(session: .shared)

    let name = "Apple Music"
    private let session: AppleMusicSession
    private let preferredLanguage: String?
    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(
        session: AppleMusicSession,
        preferredLanguage: String? = nil,
        fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await Catalog.receive($0) }
    ) {
        self.session = session
        self.preferredLanguage = preferredLanguage
        self.fetch = fetch
    }

    private struct SearchResponse: Decodable {
        struct Results: Decodable {
            struct Songs: Decodable { let data: [SongItem]? }
            let songs: Songs?
        }
        let results: Results?
    }

    private struct SongItem: Decodable, Sendable {
        struct Attributes: Decodable, Sendable {
            let name: String?
            let artistName: String?
            let albumName: String?
            let durationInMillis: Double?
            let hasLyrics: Bool?
            let hasTimeSyncedLyrics: Bool?
        }
        let id: String
        let attributes: Attributes?
    }

    private struct LyricResponse: Decodable {
        struct Item: Decodable {
            struct Attributes: Decodable {
                let ttml: String?
                let ttmlLocalizations: String?
            }
            let attributes: Attributes?
        }
        let data: [Item]?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        guard case .connected(let storefront) = await session.state,
            let userToken = await session.userToken(), !userToken.isEmpty
        else { return [] }

        let maxFetch = min(limit, 2)
        let preferredLang = preferredLanguage ?? L10n.currentCode
        let langTag = preferredLang == "zh-Hans" ? "zh-Hans-CN" : "en-US"
        let chineseCatalog = ["cn", "tw", "hk", "mo"].contains(storefront)
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: chineseCatalog)

        var matched: [(song: SongItem, title: String, artist: String, album: String, duration: Double, score: Double)] =
            []
        var seenIDs: Set<String> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            let term = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
            guard let searchURL = makeSearchURL(storefront: storefront, term: term, langTag: langTag) else { continue }
            do {
                guard let data = try await authorizedRead(url: searchURL, userToken: userToken, allow404: false) else {
                    // Session expired or unauthorized; yield cleanly without tripping circuit breaker.
                    return []
                }
                anyAnswered = true
                let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
                for item in decoded.results?.songs?.data ?? [] {
                    guard seenIDs.insert(item.id).inserted,
                        let attrs = item.attributes,
                        attrs.hasLyrics != false,
                        let title = attrs.name, !title.isEmpty
                    else { continue }
                    let artist = attrs.artistName ?? ""
                    let album = attrs.albumName ?? ""
                    let duration = (attrs.durationInMillis ?? 0) / 1000
                    guard
                        var score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: title,
                            candidateArtists: artist.isEmpty ? [] : [artist],
                            candidateAlbum: album,
                            candidateDuration: duration
                        )
                    else { continue }
                    if attrs.hasTimeSyncedLyrics == true { score += 15 }
                    matched.append((item, title, artist, album, duration, score))
                }
                if matched.count >= maxFetch { break }
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }

        matched.sort { $0.score > $1.score }
        let top = Array(matched.prefix(maxFetch))
        let results = try await concurrentCompactMap(top) { entry -> LyricCandidate? in
            guard
                let lines = try await fetchLyricLines(
                    songID: entry.song.id,
                    storefront: storefront,
                    langTag: langTag,
                    preferredLanguage: preferredLang,
                    userToken: userToken
                ),
                LyricRanking.isValidSynced(lines)
            else { return nil }
            let lyrics = Lyrics(
                lines: lines,
                source: name,
                fetchedAt: Date(),
                matchedTitle: entry.title,
                matchedArtist: entry.artist,
                matchedAlbum: entry.album
            )
            return LyricCandidate(
                lyrics: lyrics,
                matchedTitle: entry.title,
                matchedArtist: entry.artist,
                matchedAlbum: entry.album,
                reportedDuration: entry.duration
            )
        }

        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func fetchLyricLines(
        songID: String,
        storefront: String,
        langTag: String,
        preferredLanguage: String,
        userToken: String
    ) async throws -> [Line]? {
        for endpoint in ["syllable-lyrics", "lyrics"] {
            try Task.checkCancellation()
            guard
                let url = makeLyricURL(
                    storefront: storefront, songID: songID, endpoint: endpoint, langTag: langTag)
            else { continue }
            guard let data = try await authorizedRead(url: url, userToken: userToken, allow404: true) else {
                // If session became expired mid-request, stop immediately.
                if await session.state == .expired { return nil }
                continue
            }
            if let lines = Self.parseLyricResponse(data, preferredLanguage: preferredLanguage), !lines.isEmpty {
                return lines
            }
        }
        return nil
    }

    static func parseLyricResponse(_ data: Data, preferredLanguage: String = L10n.currentCode) -> [Line]? {
        guard let resp = try? JSONDecoder().decode(LyricResponse.self, from: data),
            let attrs = resp.data?.first?.attributes
        else { return nil }

        let locText = attrs.ttmlLocalizations?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawText = attrs.ttml?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var fallbackTranslations: [String: String] = [:]
        if !locText.isEmpty {
            let locData = Data(locText.utf8)
            if let parsed = try? TimedText.parse(
                locData, fallbackTranslations: [:], preferredLanguage: preferredLanguage),
                LyricRanking.isValidSynced(parsed)
            {
                return parsed
            }
            fallbackTranslations = TimedText.extractHeaderTranslations(
                from: locData, preferredLanguage: preferredLanguage)
        }

        guard !rawText.isEmpty else { return nil }
        return try? TimedText.parse(
            Data(rawText.utf8),
            fallbackTranslations: fallbackTranslations,
            preferredLanguage: preferredLanguage
        )
    }

    private func authorizedRead(url: URL, userToken: String, allow404: Bool) async throws -> Data? {
        for attempt in 0..<2 {
            try Task.checkCancellation()
            let devToken = try await session.developerToken(forceRefresh: attempt > 0)
            var req = URLRequest(url: url, timeoutInterval: 8)
            req.setValue("Bearer \(devToken)", forHTTPHeaderField: "Authorization")
            req.setValue(userToken, forHTTPHeaderField: "media-user-token")
            req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
            req.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
            let (data, resp) = try await fetch(req)
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 401 && attempt == 0 { continue }
            if http.statusCode == 401 || http.statusCode == 403 {
                await session.markExpired()
                return nil
            }
            if http.statusCode == 404 && allow404 { return nil }
            guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
        await session.markExpired()
        return nil
    }

    private func makeSearchURL(storefront: String, term: String, langTag: String) -> URL? {
        var comps = URLComponents(string: "https://amp-api.music.apple.com/v1/catalog/\(storefront)/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "l", value: langTag),
        ]
        return comps?.url
    }

    private func makeLyricURL(storefront: String, songID: String, endpoint: String, langTag: String) -> URL? {
        var comps = URLComponents(
            string: "https://amp-api.music.apple.com/v1/catalog/\(storefront)/songs/\(songID)/\(endpoint)"
        )
        comps?.queryItems = [
            URLQueryItem(name: "l", value: langTag),
            URLQueryItem(name: "extend", value: "ttmlLocalizations"),
        ]
        return comps?.url
    }
}
