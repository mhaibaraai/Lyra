import Foundation

struct NetEase: LyricsProvider {
    let name = "网易云音乐"
    private let api = Catalog(host: "music.163.com")

    struct Search: Decodable {
        struct Results: Decodable { let songs: [Song]? }
        struct Song: Decodable, Sendable {
            struct Label: Decodable, Sendable { let name: String }
            let id: Int
            let name: String
            let artists: [Label]
            let album: Label
            let duration: Double
        }
        let code: Int
        let result: Results?
    }

    struct Response: Decodable {
        struct Content: Decodable { let lyric: String? }
        let code: Int
        let yrc, lrc, tlyric: Content?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: true)
        var matched: [(song: Search.Song, score: Double)] = []
        var seen: Set<Int> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            do {
                let query = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
                let data = try await api.read(
                    "/api/search/get",
                    ["s": query, "type": "1", "limit": "15", "offset": "0"]
                )
                let result = try JSONDecoder().decode(Search.self, from: data)
                guard result.code == 200 else { throw URLError(.badServerResponse) }
                anyAnswered = true

                for song in result.result?.songs ?? [] {
                    guard seen.insert(song.id).inserted else { continue }
                    guard
                        let score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: song.name,
                            candidateArtists: song.artists.map(\.name),
                            candidateAlbum: song.album.name,
                            candidateDuration: song.duration / 1000
                        )
                    else { continue }
                    matched.append((song, score))
                }
                if matched.count >= limit { break }
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }

        matched.sort { $0.score > $1.score }
        let top = Array(matched.prefix(limit))
        let candidates = try await concurrentCompactMap(top) { entry -> LyricCandidate? in
            let payload = try await api.read(
                "/api/song/lyric",
                ["id": String(entry.song.id), "lv": "-1", "kv": "-1", "tv": "-1", "yv": "-1"]
            )
            let dur = entry.song.duration / 1000
            guard var parsed = try parse(payload, duration: dur > 0 ? dur : track.duration) else { return nil }
            let artistName = entry.song.artists.map(\.name).joined(separator: ", ")
            parsed.matchedTitle = entry.song.name
            parsed.matchedArtist = artistName
            parsed.matchedAlbum = entry.song.album.name
            return LyricCandidate(
                lyrics: parsed,
                matchedTitle: entry.song.name,
                matchedArtist: artistName,
                matchedAlbum: entry.song.album.name,
                reportedDuration: dur
            )
        }

        if candidates.isEmpty, !anyAnswered, let lastError { throw lastError }
        return candidates
    }

    func parse(_ data: Data, duration: Double) throws -> Lyrics? {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 200 else { throw URLError(.badServerResponse) }
        var lines = YRC.parse(response.yrc?.lyric ?? "")
        if lines.isEmpty { lines = LRCParser.parse(response.lrc?.lyric ?? "", duration: duration) }
        guard lines.contains(where: { !$0.isBlank }) else { return nil }
        let translations = LRCParser.parse(response.tlyric?.lyric ?? "", duration: duration)
        LyricMerge.attachTranslations(translations, to: &lines, tolerance: 0.45)
        return Lyrics(lines: lines, source: name, fetchedAt: Date())
    }
}

enum YRC {
    private static let marker = try! NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)"#)

    static func parse(_ text: String) -> [Line] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            guard raw.first == "[", let close = raw.firstIndex(of: "]") else { return nil }
            let parts = raw[raw.index(after: raw.startIndex)..<close].split(separator: ",")
            guard parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]),
                a >= 0, b > 0, a + b <= 86_400_000
            else { return nil }
            let string = String(raw[raw.index(after: close)...])
            let ns = string as NSString
            let tags = marker.matches(in: string, range: NSRange(location: 0, length: ns.length))
            var words: [Word] = []
            for (i, tag) in tags.enumerated() {
                let next = i + 1 < tags.count ? tags[i + 1].range.location : ns.length
                let value = ns.substring(
                    with: NSRange(location: tag.range.upperBound, length: next - tag.range.upperBound))
                guard let t = Double(ns.substring(with: tag.range(at: 1))),
                    let length = Double(ns.substring(with: tag.range(at: 2))),
                    length >= 0, t + length <= 86_400_000
                else { return nil }
                words.append(Word(start: t / 1000, end: (t + length) / 1000, text: value))
            }
            let merged = LyricMerge.mergeWhitespaceTokens(words)
            guard !merged.isEmpty else { return nil }
            return Line(start: a / 1000, end: (a + b) / 1000, words: merged)
        }.sorted { $0.start < $1.start }
    }
}
