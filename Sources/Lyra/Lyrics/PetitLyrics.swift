import Foundation

/// PetitLyrics 歌词源：日本官方/社区逐字与逐行歌词库，专补日语与 ACG 曲目。
struct PetitLyrics: LyricsProvider {
    let name = "PetitLyrics"

    private struct Client: Sendable {
        let host: String
        let appID: String
        let terminalType: String
    }

    private static let clients = [
        Client(host: "p1.petitlyrics.com", appID: "p1110417", terminalType: "10"),
        Client(host: "p0.petitlyrics.com", appID: "p1232089", terminalType: "4"),
        Client(host: "on.petitlyrics.com", appID: "on354007", terminalType: "0"),
    ]

    private static let altScriptTitleRegex = try! NSRegularExpression(
        pattern: #"(?i)[(（\[［【]\s*(?:romaji|roma|ローマ字|ひらがな|かな|english|translation|和訳|英訳|中文|日本語訳)[^)）\]］】]*[)）\]］】]"#
    )

    struct Song: Sendable {
        var lyricsID = ""
        var title = ""
        var artist = ""
        var album = ""
        var durationMs = 0
        var lyricsType = ""
        var isOfficial = false
        var lyricsData = ""

        var durationSeconds: Double { durationMs > 0 ? Double(durationMs) / 1000 : 0 }
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, !track.title.isEmpty else { return [] }
        let maxFetch = min(limit, 2)
        let variants = TrackMatch.queryVariants(for: track, chineseCatalog: false)
        var scored: [(song: Song, score: Double)] = []
        var seen: Set<String> = []
        var lastError: Error?
        var anyAnswered = false

        for variant in variants {
            try Task.checkCancellation()
            do {
                let songs = try await searchSongs(
                    title: variant.title, artist: variant.artist, duration: track.duration)
                anyAnswered = true
                for song in songs {
                    guard !song.lyricsID.isEmpty, seen.insert(song.lyricsID).inserted else { continue }
                    guard song.lyricsType == "3" || song.lyricsType == "2" else { continue }
                    let nsTitle = song.title as NSString
                    if Self.altScriptTitleRegex.firstMatch(
                        in: song.title, range: NSRange(location: 0, length: nsTitle.length)) != nil
                    {
                        continue
                    }
                    guard
                        var score = TrackMatch.metadataScore(
                            track: track,
                            candidateTitle: song.title,
                            candidateArtists: [song.artist],
                            candidateAlbum: song.album,
                            candidateDuration: song.durationSeconds
                        )
                    else { continue }
                    if song.lyricsType == "3" { score += 40 }
                    if song.isOfficial { score += 25 }
                    scored.append((song, score))
                }
                if scored.count >= maxFetch { break }
            } catch {
                if isCancellationError(error) { throw CancellationError() }
                lastError = error
            }
        }

        scored.sort { $0.score > $1.score }
        let top = Array(scored.prefix(maxFetch))
        let results = try await concurrentCompactMap(top) { entry -> LyricCandidate? in
            let effDuration = entry.song.durationSeconds > 0 ? entry.song.durationSeconds : track.duration
            let lines = try await fetchLyricLines(song: entry.song, duration: effDuration)
            guard LyricRanking.isValidSynced(lines) else { return nil }
            let lyrics = Lyrics(
                lines: lines,
                source: name,
                fetchedAt: Date(),
                matchedTitle: entry.song.title,
                matchedArtist: entry.song.artist,
                matchedAlbum: entry.song.album
            )
            return LyricCandidate(
                lyrics: lyrics,
                matchedTitle: entry.song.title,
                matchedArtist: entry.song.artist,
                matchedAlbum: entry.song.album,
                reportedDuration: entry.song.durationSeconds
            )
        }

        if results.isEmpty, !anyAnswered, let lastError { throw lastError }
        return results
    }

    private func searchSongs(title: String, artist: String, duration: Double) async throws -> [Song] {
        let params = [
            "key_title": title,
            "key_artist": artist,
            "key_album": "",
            "key_duration": (!TrackMatch.relaxedSearch && duration > 0) ? String(Int((duration * 1000).rounded())) : "",
            "lyricsType": "3",
            "maxCount": "15",
        ]
        let (_, songs) = try await postWithFailover(params: params)
        return songs
    }

    private func fetchLyricLines(song: Song, duration: Double) async throws -> [Line] {
        if song.lyricsType == "2" {
            async let timedFetch = try postWithFailover(
                params: ["key_lyricsId": song.lyricsID, "lyricsType": "2"])
            async let plainFetch = try postWithFailover(
                params: ["key_lyricsId": song.lyricsID, "lyricsType": "1"])
            let (timedRes, plainRes) = try await (timedFetch, plainFetch)
            if let timedData = (timedRes.1.first(where: { $0.lyricsID == song.lyricsID }) ?? timedRes.1.first)?
                .lyricsData,
                let timestampsMs = Self.decodeBinaryLineTimes(timedData),
                let plainData = (plainRes.1.first(where: { $0.lyricsID == song.lyricsID }) ?? plainRes.1.first)?
                    .lyricsData,
                let raw = Data(
                    base64Encoded: plainData.trimmingCharacters(in: .whitespacesAndNewlines),
                    options: .ignoreUnknownCharacters),
                let text = String(data: raw, encoding: .utf8)
            {
                return Self.zipLineTimes(timestampsMs, text: text, duration: duration)
            }
            return []
        }

        let (_, songs) = try await postWithFailover(params: ["key_lyricsId": song.lyricsID, "lyricsType": "3"])
        guard let fetched = songs.first(where: { $0.lyricsID == song.lyricsID }) ?? songs.first else { return [] }

        if fetched.lyricsType == "3", !fetched.lyricsData.isEmpty {
            let lines = Self.parseWSYBase64(fetched.lyricsData, duration: duration)
            if !lines.isEmpty { return lines }
        }
        if fetched.lyricsType == "2", !fetched.lyricsData.isEmpty,
            let timestampsMs = Self.decodeBinaryLineTimes(fetched.lyricsData)
        {
            let (_, plainSongs) = try await postWithFailover(
                params: ["key_lyricsId": song.lyricsID, "lyricsType": "1"])
            if let plain = plainSongs.first?.lyricsData,
                let raw = Data(
                    base64Encoded: plain.trimmingCharacters(in: .whitespacesAndNewlines),
                    options: .ignoreUnknownCharacters),
                let text = String(data: raw, encoding: .utf8)
            {
                return Self.zipLineTimes(timestampsMs, text: text, duration: duration)
            }
        }
        return []
    }

    private func postWithFailover(params: [String: String]) async throws -> (String, [Song]) {
        var lastError: Error = URLError(.cannotConnectToHost)
        for client in Self.clients {
            try Task.checkCancellation()
            var body = params
            body["terminalType"] = client.terminalType
            body["clientAppId"] = client.appID
            do {
                let api = Catalog(host: client.host)
                let data = try await api.postForm("/api/GetPetitLyricsData.php", body)
                let parsed = try ResponseParser.parse(data)
                if parsed.status == "00000000" { return (parsed.status, parsed.songs) }
                lastError = URLError(.badServerResponse)
            } catch {
                if isCancellationError(error) { throw CancellationError() }
                lastError = error
            }
        }
        throw lastError
    }
}
