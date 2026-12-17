import Foundation

/// Naver VIBE 歌词源：韩语 K-pop 与韩国发行曲目的同步歌词专补。
struct Vibe: LyricsProvider {
    let name = "VIBE"
    private let api = Catalog(host: "apis.naver.com")
    private static let basePath = "/vibeWeb/musicapiweb"

    private struct SearchResponse: Decodable {
        struct Inner: Decodable {
            struct Result: Decodable { let tracks: [TrackItem]? }
            let result: Result?
        }
        let response: Inner?
    }

    private struct TrackItem: Decodable, Sendable {
        struct Artist: Decodable, Sendable { let artistName: String? }
        struct Album: Decodable, Sendable { let albumTitle: String? }
        let trackId: Int64
        let trackTitle: String
        let artists: [Artist]?
        let playTime: String?
        let hasSyncLyric: Bool?
        let isAdult: Bool?
        let album: Album?
    }

    private struct LyricResponse: Decodable {
        struct Inner: Decodable {
            struct Result: Decodable {
                struct Lyric: Decodable {
                    struct SyncLyric: Decodable {
                        struct Content: Decodable {
                            let languageType: String?
                            let text: [String]?
                        }
                        let startTimeIndex: [Double]?
                        let contents: [Content]?
                    }
                    let hasSyncLyric: Bool?
                    let syncLyric: SyncLyric?
                }
                let lyric: Lyric?
            }
            let result: Result?
        }
        let response: Inner?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        let maxFetch = min(limit, 2)
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: false)
        var scored: [(item: TrackItem, artists: [String], duration: Double, score: Double)] = []
        var seen: Set<Int64> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            let rawQuery = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
            let query = sanitizeQuery(rawQuery)
            guard !query.isEmpty else { continue }
            do {
                let items = try await searchTracks(query: query)
                anyAnswered = true
                for item in items {
                    guard item.hasSyncLyric == true, item.isAdult != true, seen.insert(item.trackId).inserted else {
                        continue
                    }
                    let artists = (item.artists ?? []).compactMap(\.artistName).filter { !$0.isEmpty }
                    let album = item.album?.albumTitle ?? ""
                    let duration = parsePlayTime(item.playTime ?? "")
                    guard
                        let score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: item.trackTitle,
                            candidateArtists: artists,
                            candidateAlbum: album,
                            candidateDuration: duration
                        )
                    else { continue }
                    scored.append((item, artists, duration, score))
                }
                if scored.count >= maxFetch { break }
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }

        scored.sort { $0.score > $1.score }
        let results = try await concurrentCompactMap(Array(scored.prefix(maxFetch))) { entry -> LyricCandidate? in
            let effDuration = entry.duration > 0 ? entry.duration : track.duration
            let lines = try await fetchLyric(trackID: entry.item.trackId, duration: effDuration, for: track)
            guard LyricRanking.isValidSynced(lines) else { return nil }
            let artistName = entry.artists.joined(separator: ", ")
            let album = entry.item.album?.albumTitle ?? ""
            let lyrics = Lyrics(
                lines: lines,
                source: name,
                fetchedAt: Date(),
                matchedTitle: entry.item.trackTitle,
                matchedArtist: artistName,
                matchedAlbum: album
            )
            return LyricCandidate(
                lyrics: lyrics,
                matchedTitle: entry.item.trackTitle,
                matchedArtist: artistName,
                matchedAlbum: album,
                reportedDuration: entry.duration
            )
        }

        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func searchTracks(query: String) async throws -> [TrackItem] {
        let data = try await api.read(
            Self.basePath + "/v4/search/track",
            ["query": query, "start": "1", "display": "15"],
            headers: ["Accept": "application/json"]
        )
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return response.response?.result?.tracks ?? []
    }

    private func fetchLyric(trackID: Int64, duration: Double, for track: TrackInfo) async throws -> [Line] {
        guard
            let data = try await api.optionalFile(
                Self.basePath + "/vibe/v4/lyric/\(trackID)",
                headers: ["Accept": "application/json"]
            )
        else { return [] }
        let response = try JSONDecoder().decode(LyricResponse.self, from: data)
        guard let sync = response.response?.result?.lyric?.syncLyric,
            let starts = sync.startTimeIndex, !starts.isEmpty,
            let contents = sync.contents, !contents.isEmpty
        else { return [] }

        let tracks = contents.compactMap { item -> (languageType: String?, text: [String])? in
            guard let text = item.text, !text.isEmpty else { return nil }
            return (item.languageType, text)
        }
        let original = Self.selectTrackTexts(from: tracks, for: track)
        return buildLines(starts: starts, texts: original, duration: duration)
    }

    static func selectTrackTexts(from tracks: [(languageType: String?, text: [String])], for track: TrackInfo)
        -> [String]
    {
        let nonEmpty = tracks.filter { !$0.text.isEmpty }
        guard !nonEmpty.isEmpty else { return [] }
        let primary = nonEmpty.filter { item in
            let lang = (item.languageType ?? "").lowercased()
            return !lang.contains("rom") && !lang.contains("pron") && !lang.contains("phon")
                && !lang.contains("translit")
        }
        let pool = primary.isEmpty ? nonEmpty : primary
        let prefersKorean =
            TrackMatch.containsHangul(track.title)
            || TrackMatch.containsHangul(track.artist)
            || TrackMatch.versionTags(title: track.title, album: track.album).contains("lang:ko")
        if prefersKorean {
            return pool.first(where: { $0.languageType?.lowercased() == "ko" })?.text ?? pool[0].text
        }
        return pool.first(where: { $0.languageType?.lowercased() != "ko" })?.text ?? pool[0].text
    }

    func buildLines(starts: [Double], texts: [String], duration: Double) -> [Line] {
        let count = min(starts.count, texts.count)
        var raw: [(Double, String)] = []
        var last = -1.0
        for i in 0..<count {
            let t = starts[i]
            guard (0...TimedText.maxSeconds).contains(t), t >= last else { continue }
            last = t
            raw.append((t, texts[i].trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return raw.enumerated().map { idx, row in
            let end = idx + 1 < raw.count ? raw[idx + 1].0 : (duration > row.0 ? duration : row.0 + 6)
            return Line(
                start: row.0, end: max(row.0 + 0.1, end),
                words: [Word(start: row.0, end: max(row.0 + 0.1, end), text: row.1)])
        }
    }

    /// VIBE's search returns zero results if the query includes "feat.", apostrophes, or "&".
    private func sanitizeQuery(_ raw: String) -> String {
        var s = TrackMatch.stripDecorations(raw)
        for ch in ["'", "’", "‘", "`"] { s = s.replacingOccurrences(of: ch, with: "") }
        s = s.replacingOccurrences(of: "&", with: " ").replacingOccurrences(of: "＆", with: " ")
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func parsePlayTime(_ text: String) -> Double {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2 || parts.count == 3 else { return 0 }
        let total = parts.reduce(0) { $0 * 60 + $1 }
        return total > 0 ? total : 0
    }
}
