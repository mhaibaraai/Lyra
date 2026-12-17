import Foundation

/// 酷我音乐歌词源：检索歌曲后并发拉取网页逐行（含内置译文）与移动端 LRCX 逐字歌词。
struct Kuwo: LyricsProvider {
    let name = "酷我音乐"
    private let searchAPI = Catalog(host: "search.kuwo.cn", origin: "https://www.kuwo.cn/")
    private let lyricAPI = Catalog(host: "kuwo.cn", origin: "https://kuwo.cn/")
    private let lrcxAPI = Catalog(host: "mlyric.kuwo.cn")

    private struct SearchResponse: Decodable {
        let abslist: [SongItem]?
    }

    private struct SongItem: Decodable {
        let musicRID: String?
        let songName: String?
        let artist: String?
        let album: String?
        let duration: String?

        enum CodingKeys: String, CodingKey {
            case musicRID = "MUSICRID"
            case songName = "SONGNAME"
            case artist = "ARTIST"
            case album = "ALBUM"
            case duration = "DURATION"
        }
    }

    private struct WebLyricResponse: Decodable {
        struct Body: Decodable {
            struct Row: Decodable {
                let time: String?
                let lineLyric: String?
            }
            let lrclist: [Row]?
        }
        let code: Int?
        let data: Body?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: true)
        var scored: [(id: String, title: String, artist: String, album: String, duration: Double, score: Double)] = []
        var seen: Set<String> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            do {
                let query = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
                let items = try await searchSongs(query: query)
                anyAnswered = true
                for item in items {
                    guard let rid = musicID(from: item.musicRID ?? ""), seen.insert(rid).inserted else { continue }
                    let title = LyricEntities.decode(item.songName ?? "").trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    let artist = LyricEntities.decode(item.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let album = LyricEntities.decode(item.album ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let duration = parseDuration(item.duration ?? "")
                    guard
                        let score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: title,
                            candidateArtists: [artist],
                            candidateAlbum: album,
                            candidateDuration: duration
                        )
                    else { continue }
                    scored.append((rid, title, artist, album, duration, score))
                }
                if scored.count >= limit { break }
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }

        scored.sort { $0.score > $1.score }
        let top = Array(scored.prefix(limit))

        let results = try await concurrentCompactMap(top) { item -> LyricCandidate? in
            let effDuration = item.duration > 0 ? item.duration : track.duration
            let variants = try await concurrentCompactMap([false, true]) { word in
                let lines =
                    word
                    ? try await fetchLrcxLines(musicID: item.id, duration: effDuration)
                    : try await fetchWebLines(musicID: item.id, duration: effDuration)
                return LyricRanking.isValidSynced(lines) ? (word, lines) : nil
            }
            let lrcLines = variants.first { !$0.0 }?.1
            let lrcxLines = variants.first { $0.0 }?.1

            var chosen: [Line]?
            if var words = lrcxLines, LyricRanking.isValidSynced(words) {
                if let web = lrcLines {
                    let trLines = web.compactMap { line -> Line? in
                        guard let tr = line.translation, !tr.isEmpty else { return nil }
                        return Line(
                            start: line.start, end: line.end, words: [Word(start: line.start, end: line.end, text: tr)])
                    }
                    LyricMerge.attachTranslations(trLines, to: &words)
                }
                chosen = words
            } else if let web = lrcLines, LyricRanking.isValidSynced(web) {
                chosen = web
            }

            guard let lines = chosen else { return nil }
            let lyrics = Lyrics(
                lines: lines,
                source: name,
                fetchedAt: Date(),
                matchedTitle: item.title,
                matchedArtist: item.artist,
                matchedAlbum: item.album
            )
            return LyricCandidate(
                lyrics: lyrics,
                matchedTitle: item.title,
                matchedArtist: item.artist,
                matchedAlbum: item.album,
                reportedDuration: item.duration
            )
        }

        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func searchSongs(query: String) async throws -> [SongItem] {
        let data = try await searchAPI.read(
            "/r.s",
            [
                "all": query,
                "ft": "music",
                "itemset": "web_2013",
                "client": "kt",
                "pn": "0",
                "rn": "15",
                "rformat": "json",
                "encoding": "utf8",
                "pcjson": "1",
                "vipver": "1",
            ]
        )
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return response.abslist ?? []
    }

    private func fetchWebLines(musicID: String, duration: Double) async throws -> [Line] {
        let data = try await lyricAPI.read("/openapi/v1/www/lyric/getlyric", ["musicId": musicID])
        let resp = try JSONDecoder().decode(WebLyricResponse.self, from: data)
        guard resp.code == 200, let rows = resp.data?.lrclist, !rows.isEmpty else { return [] }
        let parsed: [(Double, String)] = rows.compactMap { row in
            guard let tStr = row.time?.trimmingCharacters(in: .whitespaces),
                let seconds = Double(tStr), (0...TimedText.maxSeconds).contains(seconds),
                let text = row.lineLyric
            else { return nil }
            return (seconds, LyricEntities.decode(text))
        }
        return LyricMerge.extractKuwoBakedTranslations(from: parsed, duration: duration)
    }

    private func fetchLrcxLines(musicID: String, duration: Double) async throws -> [Line] {
        let data = try await lrcxAPI.read(
            "/mobi.s",
            ["f": "web", "type": "lyric", "lrcx": "1", "encode": "utf8", "rid": musicID]
        )
        guard let decoded = KuwoLRCX.decode(data) else { return [] }
        return KuwoLRCX.parse(decoded, duration: duration)
    }

    private func musicID(from rid: String) -> String? {
        guard let idx = rid.lastIndex(of: "_") else { return nil }
        let id = String(rid[rid.index(after: idx)...])
        return id.isEmpty ? nil : id
    }

    private func parseDuration(_ raw: String) -> Double {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let sec = Double(trimmed), sec.isFinite, sec >= 0 { return sec }
        let parts = trimmed.split(separator: ":")
        if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { return m * 60 + s }
        return 0
    }
}
