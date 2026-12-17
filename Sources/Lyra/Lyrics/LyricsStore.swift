import Foundation

actor LyricsStore {
    let dir: URL
    nonisolated let sources: SourceConfiguration
    let preferences: Preferences?
    let maxAutomaticCacheEntries: Int
    let maxMissingEntries: Int
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(
        providers: [LyricsProvider],
        directory: URL? = nil,
        maxAutomaticCacheEntries: Int = 1000,
        maxMissingEntries: Int = 500,
        breaker: SourceCircuitBreaker = .shared
    ) {
        self.sources = SourceConfiguration(providers, breaker: breaker)
        self.preferences = directory == nil ? Preferences() : nil
        self.maxAutomaticCacheEntries = maxAutomaticCacheEntries
        self.maxMissingEntries = maxMissingEntries
        dir =
            directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lyra/lyrics", isDirectory: true)
    }

    func resolve(_ track: TrackInfo) -> TrackInfo { track.resolved() }

    func cachedLyrics(for track: TrackInfo) -> Lyrics? {
        if let embedded = embeddedLyrics(for: track) {
            return MediaFilter.instrumental(embedded.lines) ? nil : embedded
        }
        return automaticCache(for: track)
    }

    private func embeddedLyrics(for track: TrackInfo) -> Lyrics? {
        guard let text = track.embedded, !text.isEmpty, text.utf8.count <= TimedText.maxBytes else { return nil }
        let lyrics = Lyrics(
            lines: LRCParser.parse(text, duration: track.duration), source: "Apple Music", fetchedAt: Date())
        return lyrics.isPlayable ? lyrics : nil
    }

    private func automaticCache(for track: TrackInfo) -> Lyrics? {
        let file = dir.appendingPathComponent(track.cacheKey + ".json")
        guard let data = try? Data(contentsOf: file),
            let cached = try? decoder.decode(Lyrics.self, from: data),
            cached.isPlayable
        else { return nil }
        return MediaFilter.instrumental(cached.lines) ? nil : cached
    }

    func write(_ lyrics: Lyrics, to file: URL) throws {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try encoder.encode(lyrics).write(to: file, options: .atomic)
    }

    func pin(_ url: URL, track: TrackInfo) throws -> Lyrics {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard url.isFileURL, size > 0, size <= TimedText.maxBytes else { throw CocoaError(.fileReadCorruptFile) }
        let data = try Data(contentsOf: url)
        guard data.count <= TimedText.maxBytes else { throw CocoaError(.fileReadCorruptFile) }
        let lines: [Line]
        switch url.pathExtension.lowercased() {
        case "ttml": lines = try TimedText.parse(data)
        case "yrc": lines = YRC.parse(String(decoding: data, as: UTF8.self))
        case "krc": lines = KugouKRC.parse(KugouKRC.decryptBytes(data) ?? String(decoding: data, as: UTF8.self))
        case "lrc": lines = LRCParser.parse(String(decoding: data, as: UTF8.self), duration: track.duration)
        default: throw CocoaError(.fileReadUnsupportedScheme)
        }
        guard lines.allSatisfy(\.isValid), lines.contains(where: { !$0.isBlank }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let lyrics = Lyrics(lines: lines, source: "本地", fetchedAt: Date())
        try lock(lyrics, for: track)
        return lyrics
    }

    func lyrics(for track: TrackInfo, forceRefresh: Bool, pinned: Bool = false) async throws -> Lyrics? {
        if pinned {
            let url = localURL(for: track)
            let value = try decoder.decode(Lyrics.self, from: Data(contentsOf: url))
            guard value.isPlayable else { throw CocoaError(.fileReadCorruptFile) }
            return value
        }
        if let embedded = embeddedLyrics(for: track) {
            return MediaFilter.instrumental(embedded.lines) ? nil : embedded
        }
        if !forceRefresh, let local = automaticCache(for: track) { return local }

        let scope = sources.snapshot()
        let outcome = try await sources.collectRanked(
            for: track, perProviderLimit: 3, earlySettle: true, useCircuitBreaker: !forceRefresh, configuration: scope)
        try scope.check()
        if let best = outcome.best {
            let file = dir.appendingPathComponent(track.cacheKey + ".json")
            try write(best.lyrics, to: file)
            try forgetMissing(track)
            pruneAutomaticCache()
            return best.lyrics
        }
        if !scope.providers.isEmpty, outcome.anySucceeded, outcome.lastError == nil {
            try noteMissing(track)
        }
        if let failure = outcome.lastError {
            throw failure
        }
        return nil
    }
}
