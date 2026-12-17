import Foundation

struct QQMusic: LyricsProvider {
    let name = "QQ 音乐"
    private static let hosts = ["c.y.qq.com", "shc.y.qq.com", "i.y.qq.com"]
    private let catalogs = hosts.map { Catalog(host: $0, origin: "https://y.qq.com/") }

    private static let resultRegex = try! NSRegularExpression(pattern: #"<result>(-?\d+)</result>"#)
    private static let contentRegex = try! NSRegularExpression(
        pattern: #"<content(?:\s[^>]*)?><!\[CDATA\[(.*?)\]\]></content>"#, options: [.dotMatchesLineSeparators])
    private static let transRegex = try! NSRegularExpression(
        pattern: #"<contentts(?:\s[^>]*)?><!\[CDATA\[(.*?)\]\]></contentts>"#, options: [.dotMatchesLineSeparators])

    private struct Search: Decodable {
        struct Results: Decodable {
            struct Songs: Decodable { let list: [Song] }
            let song: Songs
        }
        struct Song: Decodable, Sendable {
            struct Singer: Decodable, Sendable { let name: String }
            let songid: Int64?
            let songmid, songname, albumname: String
            let interval: Double
            let singer: [Singer]
        }
        let code: Int
        let data: Results?
    }

    private struct Response: Decodable {
        let code: Int
        let lyric, trans: String?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: true)
        var matched: [(song: Search.Song, score: Double)] = []
        var seen: Set<String> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            do {
                let query = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
                let songs = try await searchSongs(query: query)
                anyAnswered = true
                for song in songs {
                    guard seen.insert(song.songmid).inserted else { continue }
                    guard
                        let score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: song.songname,
                            candidateArtists: song.singer.map(\.name),
                            candidateAlbum: song.albumname,
                            candidateDuration: song.interval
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
        let results = try await concurrentCompactMap(Array(matched.prefix(limit))) { entry -> LyricCandidate? in
            let effDuration = entry.song.interval > 0 ? entry.song.interval : track.duration
            guard var lyrics = try await fetchLyric(song: entry.song, duration: effDuration) else { return nil }
            let artistName = entry.song.singer.map(\.name).joined(separator: ", ")
            lyrics.matchedTitle = entry.song.songname
            lyrics.matchedArtist = artistName
            lyrics.matchedAlbum = entry.song.albumname
            return LyricCandidate(
                lyrics: lyrics,
                matchedTitle: entry.song.songname,
                matchedArtist: artistName,
                matchedAlbum: entry.song.albumname,
                reportedDuration: entry.song.interval
            )
        }

        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func searchSongs(query: String) async throws -> [Search.Song] {
        let data = try await withHostFailover { api in
            try await api.read(
                "/soso/fcgi-bin/client_search_cp",
                ["w": query, "n": "15", "p": "1", "format": "json"]
            )
        }
        let response = try JSONDecoder().decode(Search.self, from: data)
        guard response.code == 0 else { throw URLError(.badServerResponse) }
        return response.data?.song.list ?? []
    }

    private func fetchLyric(song: Search.Song, duration: Double) async throws -> Lyrics? {
        var qrcLines: [Line] = []
        var qrcTrans: [Line] = []

        if let songID = song.songid, songID > 0 {
            if let qrc = try? await fetchQRC(songID: songID, duration: duration) {
                qrcLines = qrc.lines
                qrcTrans = qrc.translations
            }
        }

        // Fetch line-level API when QRC failed or lacked Chinese translation.
        var lrcLines: [Line] = []
        var lrcTrans: [Line] = []
        if qrcLines.isEmpty || qrcTrans.isEmpty {
            do {
                let lrcData = try await withHostFailover { api in
                    try await api.read(
                        "/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
                        ["songmid": song.songmid, "format": "json", "nobase64": "1"]
                    )
                }
                if let parsed = try decodeLineResponse(lrcData, duration: duration) {
                    lrcLines = parsed.lines
                    lrcTrans = parsed.translations
                }
            } catch {
                if qrcLines.isEmpty || isCancellationError(error) { throw error }
            }
        }

        var chosen = !qrcLines.isEmpty ? qrcLines : lrcLines
        guard chosen.contains(where: { !$0.isBlank }) else { return nil }
        let translations = !qrcTrans.isEmpty ? qrcTrans : lrcTrans
        LyricMerge.attachTranslations(translations, to: &chosen, tolerance: 0.45)
        return Lyrics(lines: chosen, source: name, fetchedAt: Date())
    }

    private func fetchQRC(songID: Int64, duration: Double) async throws -> (lines: [Line], translations: [Line])? {
        let data = try await withHostFailover { api in
            try await api.postForm(
                "/qqmusic/fcgi-bin/lyric_download.fcg",
                ["version": "15", "miniversion": "82", "lrctype": "4", "musicid": String(songID)]
            )
        }
        let body = String(decoding: data, as: UTF8.self)
        guard let code = extractFirstCapture(Self.resultRegex, in: body), code == "0" else { return nil }

        var lines: [Line] = []
        if let hexContent = extractFirstCapture(Self.contentRegex, in: body), !hexContent.isEmpty,
            let decrypted = QQQRC.decryptHex(hexContent)
        {
            if let content = QQQRC.extractContent(decrypted) {
                lines = QQQRC.parse(content)
            }
            if lines.isEmpty {
                lines = LRCParser.parse(LyricEntities.decode(decrypted), duration: duration)
            }
        }

        var trans: [Line] = []
        if let rawTrans = extractFirstCapture(Self.transRegex, in: body), !rawTrans.isEmpty {
            let decodedTrans: String
            if let dec = QQQRC.decryptHex(rawTrans) {
                decodedTrans = QQQRC.extractContent(dec) ?? dec
            } else {
                decodedTrans = rawTrans
            }
            trans = LRCParser.parse(LyricEntities.decode(decodedTrans), duration: duration)
        }

        return (lines, trans)
    }

    private func decodeLineResponse(_ data: Data, duration: Double) throws -> (lines: [Line], translations: [Line])? {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 0 else { throw URLError(.badServerResponse) }
        guard let text = response.lyric else { return nil }
        let lines = LRCParser.parse(LyricEntities.decode(text), duration: duration)
        let translations = LRCParser.parse(LyricEntities.decode(response.trans ?? ""), duration: duration)
        return (lines, translations)
    }

    func parse(_ data: Data, duration: Double) throws -> Lyrics? {
        guard var decoded = try decodeLineResponse(data, duration: duration),
            decoded.lines.contains(where: { !$0.isBlank })
        else { return nil }
        LyricMerge.attachTranslations(decoded.translations, to: &decoded.lines, tolerance: 0.45)
        return Lyrics(lines: decoded.lines, source: name, fetchedAt: Date())
    }

    private func extractFirstCapture(_ regex: NSRegularExpression, in text: String) -> String? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func withHostFailover<T>(_ operation: (Catalog) async throws -> T) async throws -> T {
        var lastError: Error = URLError(.cannotConnectToHost)
        for catalog in catalogs {
            try Task.checkCancellation()
            do {
                return try await operation(catalog)
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }
        throw lastError
    }
}
