import Foundation

/// 酷狗音乐歌词源：通过 HTTPS song_search_v2 检索歌曲，按 hash 拉取 KRC 逐字歌词与内嵌中文译文。
struct Kugou: LyricsProvider {
    let name = "酷狗音乐"
    private let searchAPI = Catalog(host: "songsearch.kugou.com")
    private let krcPrimary = Catalog(host: "krcs.kugou.com")
    private let krcFallback = Catalog(host: "lyrics.kugou.com")

    private struct SongSearchResponse: Decodable {
        struct Body: Decodable { let lists: [SongItem]? }
        let status: Int?
        let data: Body?
    }

    private struct SongItem: Decodable, Sendable {
        let fileHash: String?
        let songName: String?
        let singerName: String?
        let albumName: String?
        let duration: Double?
        let group: [SongItem]?

        enum CodingKeys: String, CodingKey {
            case fileHash = "FileHash"
            case songName = "SongName"
            case singerName = "SingerName"
            case albumName = "AlbumName"
            case duration = "Duration"
            case group = "Grp"
        }
    }

    private struct LyricSearchResponse: Decodable {
        struct Candidate: Decodable {
            let id: String?
            let accesskey: String?
            let song: String?
            let singer: String?
            let duration: Double?
        }
        let candidates: [Candidate]?
    }

    private struct LyricDownloadResponse: Decodable {
        let content: String?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: true)
        var scoredSongs: [(item: SongItem, hash: String, title: String, artist: String, album: String, score: Double)] =
            []
        var seenHashes: Set<String> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            do {
                let query = variant.artist.isEmpty ? variant.title : "\(variant.artist) \(variant.title)"
                let songs = try await searchSongs(keyword: query)
                anyAnswered = true
                for raw in flatten(songs) {
                    guard let hash = raw.fileHash, !hash.isEmpty, seenHashes.insert(hash).inserted else { continue }
                    let title = cleanTag(raw.songName ?? "")
                    let artist = cleanTag(raw.singerName ?? "")
                    let album = cleanTag(raw.albumName ?? "")
                    let dur = raw.duration ?? 0
                    guard
                        let score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: title,
                            candidateArtists: [artist],
                            candidateAlbum: album,
                            candidateDuration: dur
                        )
                    else { continue }
                    scoredSongs.append((raw, hash, title, artist, album, score))
                }
                if scoredSongs.count >= limit { break }
            } catch {
                if isCancellationError(error) { throw CancellationError() }
                lastError = error
            }
        }

        scoredSongs.sort { $0.score > $1.score }
        let topSongs = Array(scoredSongs.prefix(limit))

        var results: [LyricCandidate] = []
        var downloadFailure: Error?
        do {
            results = try await concurrentCompactMap(topSongs) { song -> LyricCandidate? in
                let durationMs = Int(((song.item.duration ?? track.duration) * 1000).rounded())
                guard
                    let lines = try await fetchLyricByHash(
                        hash: song.hash,
                        keyword: "\(song.artist) - \(song.title)",
                        durationMs: durationMs,
                        trackDuration: song.item.duration ?? track.duration
                    ), !lines.isEmpty
                else { return nil }
                let lyrics = Lyrics(
                    lines: lines,
                    source: name,
                    fetchedAt: Date(),
                    matchedTitle: song.title,
                    matchedArtist: song.artist,
                    matchedAlbum: song.album
                )
                return LyricCandidate(
                    lyrics: lyrics,
                    matchedTitle: song.title,
                    matchedArtist: song.artist,
                    matchedAlbum: song.album,
                    reportedDuration: song.item.duration ?? 0
                )
            }

        } catch {
            if isCancellationError(error) { throw error }
            downloadFailure = error
        }
        if results.isEmpty, track.duration > 0, let fallback = try await keywordFallback(track: track) {
            return [fallback]
        }
        if results.isEmpty, let downloadFailure { throw downloadFailure }
        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func searchSongs(keyword: String) async throws -> [SongItem] {
        let data = try await searchAPI.read(
            "/song_search_v2",
            [
                "keyword": keyword,
                "page": "1",
                "pagesize": "15",
                "platform": "WebFilter",
            ]
        )
        let response = try JSONDecoder().decode(SongSearchResponse.self, from: data)
        guard response.status == 1 else { throw URLError(.badServerResponse) }
        return response.data?.lists ?? []
    }

    private func flatten(_ items: [SongItem]) -> [SongItem] {
        var out: [SongItem] = []
        for item in items {
            out.append(item)
            if let grp = item.group { out.append(contentsOf: grp) }
        }
        return out
    }

    private func fetchLyricByHash(hash: String, keyword: String, durationMs: Int, trackDuration: Double) async throws
        -> [Line]?
    {
        let params: [String: String] = [
            "ver": "1",
            "man": "yes",
            "client": "mobi",
            "keyword": keyword,
            "duration": String(max(0, durationMs)),
            "hash": hash,
        ]
        let searchData = try await readWithFallback(path: "/search", params: params)
        let searchResp = try JSONDecoder().decode(LyricSearchResponse.self, from: searchData)
        guard
            let first = searchResp.candidates?.first(where: { !($0.id ?? "").isEmpty && !($0.accesskey ?? "").isEmpty }
            ),
            let id = first.id, let accessKey = first.accesskey
        else { return nil }
        return try await downloadLyric(id: id, accessKey: accessKey, duration: trackDuration)
    }

    private func keywordFallback(track: TrackInfo) async throws -> LyricCandidate? {
        let variant = TrackMatch.queryVariants(for: track, chineseCatalog: true).first ?? (track.title, track.artist)
        let params: [String: String] = [
            "ver": "1",
            "man": "yes",
            "client": "pc",
            "keyword": "\(variant.artist) - \(variant.title)",
            "duration": TrackMatch.relaxedSearch ? "0" : String(Int((track.duration * 1000).rounded())),
            "hash": "",
        ]
        let searchData = try await readWithFallback(path: "/search", params: params)
        let searchResp = try JSONDecoder().decode(LyricSearchResponse.self, from: searchData)
        var failure: Error?
        for cand in searchResp.candidates ?? [] {
            guard let id = cand.id, !id.isEmpty, let key = cand.accesskey, !key.isEmpty else { continue }
            let song = cleanTag(cand.song ?? "")
            let singer = cleanTag(cand.singer ?? "")
            let dur = (cand.duration ?? 0) / 1000
            guard
                TrackMatch.metadataScore(
                    track: track,
                    candidateTitle: song,
                    candidateArtists: [singer],
                    candidateAlbum: "",
                    candidateDuration: dur
                ) != nil
            else { continue }
            do {
                if let lines = try await downloadLyric(
                    id: id, accessKey: key, duration: dur > 0 ? dur : track.duration),
                    !lines.isEmpty
                {
                    let lyrics = Lyrics(
                        lines: lines, source: name, fetchedAt: Date(), matchedTitle: song, matchedArtist: singer)
                    return LyricCandidate(
                        lyrics: lyrics, matchedTitle: song, matchedArtist: singer, reportedDuration: dur)
                }
            } catch {
                if isCancellationError(error) { throw error }
                failure = error
            }
        }
        if let failure { throw failure }
        return nil
    }

    private func downloadLyric(id: String, accessKey: String, duration: Double) async throws -> [Line]? {
        let krcParams = [
            "ver": "1", "client": "pc", "id": id, "accesskey": accessKey, "fmt": "krc", "charset": "utf8",
        ]
        if let krcData = try? await readWithFallback(path: "/download", params: krcParams),
            let krcResp = try? JSONDecoder().decode(LyricDownloadResponse.self, from: krcData),
            let content = krcResp.content, !content.isEmpty,
            let decrypted = KugouKRC.decryptBase64(content)
        {
            let lines = KugouKRC.parse(decrypted)
            if LyricRanking.isValidSynced(lines) { return lines }
        }

        let lrcParams = [
            "ver": "1", "client": "pc", "id": id, "accesskey": accessKey, "fmt": "lrc", "charset": "utf8",
        ]
        let lrcData = try await readWithFallback(path: "/download", params: lrcParams)
        let lrcResp = try JSONDecoder().decode(LyricDownloadResponse.self, from: lrcData)
        guard let b64 = lrcResp.content, !b64.isEmpty,
            let raw = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
            let text = String(data: raw, encoding: .utf8)
        else { return nil }
        let lines = LRCParser.parse(text, duration: duration)
        return lines.contains(where: { !$0.isBlank }) ? lines : nil
    }

    private func readWithFallback(path: String, params: [String: String]) async throws -> Data {
        do {
            return try await krcPrimary.read(path, params)
        } catch {
            try Task.checkCancellation()
            return try await krcFallback.read(path, params)
        }
    }

    private func cleanTag(_ raw: String) -> String {
        LyricEntities.decode(
            raw.replacingOccurrences(of: #"</?em>"#, with: "", options: .regularExpression)
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
