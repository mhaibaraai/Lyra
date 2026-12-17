import Foundation

/// LRCLIB：开放的同步歌词库，无需账号。只发送 歌名/歌手/专辑/时长。
struct LRCLIBProvider: LyricsProvider {
    let name = "LRCLIB"

    private struct Item: Decodable {
        let id: Int?
        let trackName, artistName, albumName: String?
        let syncedLyrics: String?
        let duration: Double?
        let instrumental: Bool?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        var scored: [(item: Item, score: Double)] = []
        var seen: Set<String> = []
        var lastError: Error?
        var anyAnswered = false

        // 1. Exact endpoint with original metadata (requires artist)
        if !track.artist.isEmpty {
            var exactQuery = ["track_name": track.title, "artist_name": track.artist, "album_name": track.album]
            if track.duration > 0 { exactQuery["duration"] = String(Int(track.duration.rounded())) }
            if let url = makeURL("get", exactQuery) {
                do {
                    if let item: Item = try await request(url) {
                        anyAnswered = true
                        if let s = score(item, track) {
                            let key = dedupeKey(item)
                            if seen.insert(key).inserted { scored.append((item, s + 20)) }
                        }
                    } else {
                        anyAnswered = true
                    }
                } catch {
                    if isCancellationError(error) { throw error }
                    lastError = error
                }
            }
        }

        // 2. Search endpoint with original & cleaned query variants
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: false)
        for variant in variants {
            try Task.checkCancellation()
            var params = ["track_name": variant.title]
            if !variant.artist.isEmpty { params["artist_name"] = variant.artist }
            guard let url = makeURL("search", params) else { continue }
            do {
                if let items: [Item] = try await request(url) {
                    anyAnswered = true
                    for item in items {
                        let key = dedupeKey(item)
                        guard seen.insert(key).inserted, let s = score(item, track) else { continue }
                        scored.append((item, s))
                    }
                } else {
                    anyAnswered = true
                }
                if scored.count >= limit { break }
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }

        scored.sort { $0.score > $1.score }
        var results: [LyricCandidate] = []
        for entry in scored.prefix(limit) {
            guard let lrc = entry.item.syncedLyrics,
                let built = make(lrc, item: entry.item, track: track)
            else { continue }
            results.append(built)
        }

        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func dedupeKey(_ item: Item) -> String {
        if let id = item.id { return "id:\(id)" }
        return
            "\(item.trackName ?? "")|\(item.artistName ?? "")|\(item.albumName ?? "")|\(item.duration?.rounded() ?? 0)"
    }

    private func score(_ item: Item, _ track: TrackInfo) -> Double? {
        guard item.instrumental != true, let lrc = item.syncedLyrics, !lrc.isEmpty,
            let title = item.trackName, let artist = item.artistName
        else { return nil }
        return TrackMatch.metadataScore(
            track: track,
            candidateTitle: title,
            candidateArtists: [artist],
            candidateAlbum: item.albumName ?? "",
            candidateDuration: item.duration ?? 0
        )
    }

    private func make(_ lrc: String, item: Item, track: TrackInfo) -> LyricCandidate? {
        let dur = item.duration ?? track.duration
        let lines = LRCParser.parse(lrc, duration: dur > 0 ? dur : track.duration)
        guard lines.contains(where: { !$0.isBlank }) else { return nil }
        let title = item.trackName ?? track.title
        let artist = item.artistName ?? track.artist
        let album = item.albumName ?? ""
        let lyrics = Lyrics(
            lines: lines,
            source: name,
            fetchedAt: Date(),
            matchedTitle: title,
            matchedArtist: artist,
            matchedAlbum: album
        )
        return LyricCandidate(
            lyrics: lyrics,
            matchedTitle: title,
            matchedArtist: artist,
            matchedAlbum: album,
            reportedDuration: item.duration ?? 0
        )
    }

    private func makeURL(_ path: String, _ items: [String: String]) -> URL? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")
        c?.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c?.url
    }

    private func request<T: Decodable>(_ url: URL) async throws -> T? {
        var req = URLRequest(url: url, timeoutInterval: 6)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let product = version.map { "Lyra/\($0)" } ?? "Lyra"
        req.setValue("\(product) (macOS desktop lyrics)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await Catalog.receive(req)
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 || http.statusCode == 400 { return nil }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
