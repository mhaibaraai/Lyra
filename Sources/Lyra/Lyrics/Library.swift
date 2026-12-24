import Foundation

struct LibrarySummary {
    var count = 0
    var bytes: Int64 = 0
    var missing = 0
}

extension LyricsStore {
    private func entries(suffix: String) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isRegularFileKey])
        return try files.filter {
            let name = $0.lastPathComponent
            return try name.count == 64 + suffix.count && name.hasSuffix(suffix)
                && name.prefix(64).allSatisfy(\.isHexDigit)
                && ($0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true)
        }
    }

    func summary() throws -> LibrarySummary {
        let files = try entries(suffix: ".json")
        var result = LibrarySummary(count: files.count, missing: try entries(suffix: ".missing").count)
        for file in files {
            result.bytes += Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        }
        return result
    }

    func clearAutomatic() throws {
        for file in try entries(suffix: ".json") { try FileManager.default.removeItem(at: file) }
    }

    /// Evicts oldest automatic `.json` cache entries beyond `maxAutomaticCacheEntries`.
    /// Never removes `.local.json` user-pinned or imported lyrics.
    func pruneAutomaticCache() {
        pruneFiles(suffix: ".json", limit: maxAutomaticCacheEntries)
    }

    private func pruneFiles(suffix: String, limit: Int) {
        guard limit > 0,
            let files = try? entries(suffix: suffix),
            files.count > limit
        else { return }
        let dated = files.map { url -> (URL, Date) in
            let date =
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? .distantPast
            return (url, date)
        }.sorted { $0.1 > $1.1 }
        for (url, _) in dated.dropFirst(limit) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func localURL(for track: TrackInfo) -> URL {
        dir.appendingPathComponent(track.cacheKey + ".local.json")
    }

    func isLocked(_ track: TrackInfo) -> Bool {
        FileManager.default.fileExists(atPath: localURL(for: track).path)
            || preferences?.isPinned(for: track.cacheKey) == true
    }

    func lock(_ value: Lyrics, for track: TrackInfo) throws {
        guard value.isPlayable else { throw CocoaError(.fileReadCorruptFile) }
        try write(value, to: localURL(for: track))
        preferences?.setPinned(true, for: track.cacheKey)
        do { try forgetMissing(track) } catch { NSLog("Lyra: 无法清除待匹配记录 (%ld)", (error as NSError).code) }
    }

    func unlock(for track: TrackInfo) throws {
        try Task.checkCancellation()
        let file = localURL(for: track)
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        preferences?.setPinned(false, for: track.cacheKey)
    }

    /// Concurrently queries all enabled providers, ranks candidates, and surfaces an
    /// enhanced borrowed-translation pick first whenever applicable.
    /// When strict matching succeeds with zero results, falls back to relaxed matching
    /// so exclusive live/edition tracks can still return selectable alternatives.
    func search(_ track: TrackInfo, relaxed: Bool = false) async throws -> [Lyrics] {
        var outcome = try await sources.collectRanked(for: track, perProviderLimit: 3, relaxed: relaxed)
        if !relaxed, outcome.ranked.isEmpty, outcome.anySucceeded {
            let fallback = try await sources.collectRanked(for: track, perProviderLimit: 3, relaxed: true)
            if !fallback.ranked.isEmpty {
                outcome = fallback
            }
        }
        if outcome.ranked.isEmpty, let failure = outcome.lastError {
            throw failure
        }

        var ordered: [Lyrics] = []
        if let best = outcome.best, let first = outcome.ranked.first, best.lyrics.origin != first.lyrics.origin {
            ordered.append(best.lyrics)
        }

        var seen: Set<String> = []
        for candidate in outcome.ranked {
            let lyr = candidate.lyrics
            let key =
                "\(lyr.source)|\(lyr.matchedTitle ?? "")|\(lyr.matchedArtist ?? "")|\(lyr.matchedAlbum ?? "")|\(lyr.lines.count)|\(lyr.isWordSynced)|\(lyr.hasTranslation)"
            if seen.insert(key).inserted {
                ordered.append(lyr)
            }
        }
        return ordered
    }

    func noteMissing(_ track: TrackInfo) throws {
        try Task.checkCancellation()
        var copy = track
        copy.embedded = nil
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(copy).write(
            to: dir.appendingPathComponent(track.cacheKey + ".missing"), options: .atomic)
        pruneFiles(suffix: ".missing", limit: maxMissingEntries)
    }

    func forgetMissing(_ track: TrackInfo) throws {
        let file = dir.appendingPathComponent(track.cacheKey + ".missing")
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    struct RetrySummary: Sendable {
        var found = 0
        var failed = 0
    }

    func retryMissing() async throws -> RetrySummary {
        let scope = sources.snapshot()
        var report = RetrySummary()
        for file in try entries(suffix: ".missing") {
            try scope.check()
            do {
                let track = try JSONDecoder().decode(TrackInfo.self, from: Data(contentsOf: file))
                guard track.cacheKey + ".missing" == file.lastPathComponent,
                    (0...TimedText.maxSeconds).contains(track.duration)
                else { throw CocoaError(.fileReadCorruptFile) }
                if isLocked(track) { continue }
                if try await lyrics(for: track, forceRefresh: true) != nil { report.found += 1 }
            } catch {
                try scope.check()
                report.failed += 1
                NSLog("Lyra: 重新匹配失败 (%ld)", (error as NSError).code)
            }
        }
        return report
    }
}
