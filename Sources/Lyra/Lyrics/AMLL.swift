import Foundation

/// AMLL 社区曲库：使用统一索引 `raw-lyrics-index.jsonl`（覆盖 Apple Music / Spotify / 网易云 / QQ），
/// 并通过 jsDelivr / Fastly / GitHub Raw 多镜像自动回退获取精校 TTML 逐字歌词与译文。
actor AMLL: LyricsProvider {
    static let shared = AMLL(
        indexFile: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("app.lyra.Lyra/amll-raw-index.jsonl")
    ) { url in
        try await Catalog(host: "fastly.jsdelivr.net", timeout: 8).optionalURL(url)
    }
    let name = "AMLL"
    private let mirrors = [
        "https://fastly.jsdelivr.net/gh/amll-dev/amll-ttml-db@main/",
        "https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main/",
        "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/",
    ]
    private let apiBase = "https://api.amll.dev/v1/lyrics/get"
    private let read: @Sendable (URL) async throws -> Data?
    private let indexFile: URL?

    init(indexFile: URL? = nil, read: @escaping @Sendable (URL) async throws -> Data?) {
        self.read = read
        self.indexFile = indexFile
    }

    private var entriesByTitle: [String: [Entry]]?
    private var indexTask: Task<[String: [Entry]], Error>?
    private var indexScope: QueryScope?

    static func isSafeRawFileName(_ name: String) -> Bool {
        !name.isEmpty
            && name.hasSuffix(".ttml")
            && !name.contains("/")
            && !name.contains("\\")
            && !name.contains("..")
            && !name.contains("\0")
    }

    private struct Entry: Sendable {
        let rawFile: String
        let titles: [String]
        let artists: [String]
        let albums: [String]
    }

    private struct OfficialAPIResponse: Decodable {
        struct Body: Decodable { let lyrics: String? }
        let data: Body?
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0 else { return [] }
        let maxFetch = min(limit, 2)
        var results: [LyricCandidate] = []
        var seenPaths: Set<String> = []
        var failure: Error?

        // 1. Direct Spotify ID lookup (fastest and highest confidence when available).
        if let id = track.spotifyID, id.range(of: #"^[a-zA-Z0-9]{22}$"#, options: .regularExpression) != nil {
            let path = "spotify-lyrics/\(id).ttml"
            let parsed: [Line]?
            do {
                parsed = try await fetchTTML(path: path, spotifyID: id).map(TimedText.parse)
            } catch {
                if isCancellationError(error) { throw error }
                failure = error
                parsed = nil
            }
            if let lines = parsed,
                fitsDuration(lines, trackDuration: track.duration)
            {
                seenPaths.insert(path)
                let lyrics = Lyrics(
                    lines: lines,
                    source: name,
                    fetchedAt: Date(),
                    matchedTitle: track.title,
                    matchedArtist: track.artist,
                    matchedAlbum: track.album
                )
                results.append(
                    LyricCandidate(
                        lyrics: lyrics,
                        matchedTitle: track.title,
                        matchedArtist: track.artist,
                        matchedAlbum: track.album,
                        reportedDuration: track.duration,
                        isDirectIDMatch: true
                    )
                )
            }
        }

        guard results.count < maxFetch, !track.title.isEmpty else { return results }

        // 2. Unified index lookup across all platforms using cleaned & canonical title keys.
        if entriesByTitle == nil {
            do {
                try await loadIndex()
            } catch {
                if results.isEmpty || isCancellationError(error) { throw error }
                return results
            }
        }
        guard let index = entriesByTitle else { return results }

        var keySet: Set<String> = []
        var rawKeys = [
            TrackMatch.canonical(track.title),
            TrackMatch.canonical(TrackMatch.stripDecorations(track.title)),
            TrackMatch.canonical(TrackMatch.coreTitle(track.title)),
        ]
        if TrackMatch.relaxedSearch {
            rawKeys.append(TrackMatch.canonical(TrackMatch.baseTitle(track.title)))
        }
        let titleKeys = rawKeys.filter { !$0.isEmpty && keySet.insert($0).inserted }

        var scored: [(entry: Entry, title: String, album: String, score: Double)] = []
        var seenFiles: Set<String> = []

        for key in titleKeys {
            for entry in index[key] ?? [] {
                guard seenFiles.insert(entry.rawFile).inserted else { continue }
                let bestTitle =
                    entry.titles.max {
                        TrackMatch.titleSimilarity(track.title, $0) < TrackMatch.titleSimilarity(track.title, $1)
                    } ?? ""
                let bestAlbum =
                    entry.albums.max {
                        TrackMatch.albumSimilarity(track.album, $0) < TrackMatch.albumSimilarity(track.album, $1)
                    } ?? ""
                guard
                    let score = TrackMatch.metadataScore(
                        track: track,
                        candidateTitle: bestTitle,
                        candidateArtists: entry.artists,
                        candidateAlbum: bestAlbum,
                        candidateDuration: 0
                    )
                else { continue }
                scored.append((entry, bestTitle, bestAlbum, score))
            }
        }

        scored.sort { $0.score > $1.score }
        for match in scored.prefix(maxFetch) {
            try Task.checkCancellation()
            let path = "raw-lyrics/\(match.entry.rawFile)"
            guard seenPaths.insert(path).inserted else { continue }
            let parsed: [Line]?
            do {
                parsed = try await fetchFromMirrors(path: path).map(TimedText.parse)
            } catch {
                if isCancellationError(error) { throw error }
                failure = error
                parsed = nil
            }
            if let lines = parsed,
                fitsDuration(lines, trackDuration: track.duration)
            {
                let artistStr = match.entry.artists.joined(separator: ", ")
                let lyrics = Lyrics(
                    lines: lines,
                    source: name,
                    fetchedAt: Date(),
                    matchedTitle: match.title,
                    matchedArtist: artistStr,
                    matchedAlbum: match.album
                )
                results.append(
                    LyricCandidate(
                        lyrics: lyrics,
                        matchedTitle: match.title,
                        matchedArtist: artistStr,
                        matchedAlbum: match.album,
                        reportedDuration: 0
                    )
                )
                if results.count >= maxFetch { break }
            }
        }

        if results.isEmpty, let failure { throw failure }
        return results
    }

    private func fitsDuration(_ lines: [Line], trackDuration: Double) -> Bool {
        if TrackMatch.relaxedSearch { return true }
        guard trackDuration > 0 else { return true }
        return (lines.last?.end ?? 0) <= trackDuration + 10
    }

    private func fetchTTML(path: String, spotifyID: String?) async throws -> Data? {
        do {
            if let data = try await fetchFromMirrors(path: path) { return data }
        } catch {
            if isCancellationError(error) { throw error }
        }
        guard let spotifyID,
            var comps = URLComponents(string: apiBase)
        else { return nil }
        comps.queryItems = [URLQueryItem(name: "spotifyId", value: spotifyID)]
        guard let url = comps.url,
            let raw = try await read(url),
            let xml = try JSONDecoder().decode(OfficialAPIResponse.self, from: raw).data?.lyrics,
            !xml.isEmpty
        else { return nil }
        return Data(xml.utf8)
    }

    private func fetchFromMirrors(path: String) async throws -> Data? {
        var lastError: Error?
        for base in mirrors {
            try Task.checkCancellation()
            guard let url = URL(string: base + path) else { continue }
            do {
                if let data = try await read(url) {
                    return data
                }
                // Explicit 404 from a healthy mirror means the file is not in the DB.
                return nil
            } catch {
                if isCancellationError(error) { throw error }
                lastError = error
            }
        }
        if let lastError { throw lastError }
        return nil
    }

    private func loadIndex() async throws {
        if entriesByTitle != nil { return }
        let scope = QueryScope.current
        if let existing = indexTask, indexScope === scope {
            entriesByTitle = try await existing.value
            return
        }
        let task = Task<[String: [Entry]], Error> {
            try QueryScope.current?.check()
            let data: Data
            if let file = indexFile,
                let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                Date().timeIntervalSince(modified) < 86_400,
                let cached = try? Data(contentsOf: file), !cached.isEmpty
            {
                data = cached
            } else {
                guard let downloaded = try await fetchFromMirrors(path: "metadata/raw-lyrics-index.jsonl"),
                    !downloaded.isEmpty
                else { throw CocoaError(.fileReadCorruptFile) }
                if let file = indexFile {
                    do {
                        try FileManager.default.createDirectory(
                            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try downloaded.write(to: file, options: .atomic)
                    } catch {
                        NSLog("Lyra: 曲库索引缓存失败 (%ld)", (error as NSError).code)
                    }
                }
                data = downloaded
            }

            var rows: [String: [Entry]] = [:]
            var processed = 0
            for lineData in data.split(separator: 10) {
                processed += 1
                if processed & 511 == 0 {
                    try Task.checkCancellation()
                    try QueryScope.current?.check()
                }
                autoreleasepool {
                    guard let obj = try? JSONSerialization.jsonObject(with: Data(lineData)) as? [String: Any],
                        let rawFile = obj["rawLyricFile"] as? String, Self.isSafeRawFileName(rawFile),
                        let fields = obj["metadata"] as? [[Any]]
                    else { return }

                    var titles: [String] = []
                    var artists: [String] = []
                    var albums: [String] = []
                    for pair in fields where pair.count == 2 {
                        guard let key = pair[0] as? String, let values = pair[1] as? [String] else { continue }
                        switch key {
                        case "musicName": titles.append(contentsOf: values)
                        case "artists": artists.append(contentsOf: values)
                        case "album": albums.append(contentsOf: values)
                        default: break
                        }
                    }
                    guard !titles.isEmpty else { return }
                    let entry = Entry(rawFile: rawFile, titles: titles, artists: artists, albums: albums)
                    var keys: Set<String> = []
                    for title in titles {
                        for key in [
                            TrackMatch.canonical(title),
                            TrackMatch.canonical(TrackMatch.coreTitle(title)),
                            TrackMatch.canonical(TrackMatch.baseTitle(title)),
                        ] where !key.isEmpty {
                            if keys.insert(key).inserted {
                                rows[key, default: []].append(entry)
                            }
                        }
                    }
                }
            }
            guard !rows.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            return rows
        }
        indexScope = scope
        indexTask = task
        defer {
            if indexTask == task {
                indexTask = nil
                indexScope = nil
            }
        }
        entriesByTitle = try await task.value
    }
}
