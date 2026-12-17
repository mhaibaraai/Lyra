import Foundation
import Testing

@testable import Lyra

@Test @MainActor func backgroundCorrectionsDoNotTakeOver() {
    let music = ScriptPlayerSource(.music)
    let spotify = ScriptPlayerSource(.spotify)
    let hub = SourceHub([music, spotify])
    var events: [String] = []
    hub.onChange = { events.append($0.track?.title ?? "-") }
    func play(_ source: ScriptPlayerSource, _ title: String) {
        let song = TrackInfo(title: title, artist: "Singer", album: "", duration: 90)
        source.onChange?(PlaybackState(status: .playing, track: song))
    }
    play(music, "A")
    play(spotify, "B")
    play(music, "A")
    #expect(events == ["A", "B"])
    spotify.onChange?(PlaybackState(status: .paused))
    #expect(events == ["A", "B", "A"])
}

@Test func languageEditionsKeepSeparateLocks() {
    let song = TrackInfo(title: "Song", artist: "Singer", album: "Japanese Version", duration: 100)
    var other = song
    other.album = "Korean Version"
    #expect(!song.sameRecording(as: other))
    other.album = "Japanese Version Remastered"
    #expect(!song.sameRecording(as: other))
}

@Test func shortGapWithExplicitBlankStaysVisible() {
    let lines = LRCParser.parse("[00:01]first\n[00:03]\n[00:05]next", duration: 100)
    #expect(LyricSchedule.decide(at: 3.5, in: lines).presentation == .lyric(index: 0, nextIndex: 2, elapsed: 2))
}

@Test func untimedSpanInheritsLineTiming() throws {
    let xml = #"<tt><body><p begin="1s" end="3s"><span>Hello</span></p></body></tt>"#
    let lines = try TimedText.parse(Data(xml.utf8))
    #expect(lines.first?.text == "Hello")
}

@Test func boundedLongLineLayout() {
    let text = String(repeating: "歌", count: 400)
    let line = Line(start: 0, end: 5, words: [Word(start: 0, end: 5, text: text)])
    var calls = 0
    let parts = LyricWrap.wrap(line, maxExtent: 30) { value in
        calls += 1
        return CGFloat(value.count)
    }
    #expect(parts.map(\.text).joined() == text)
    #expect(calls < 1000)
}

@Test func downloadTimeoutDoesNotMeanNoLyrics() async {
    do {
        let _: [Int] = try await concurrentCompactMap([1, 2]) { _ in throw URLError(.timedOut) }
        Issue.record("Candidate timeouts must be reported")
    } catch { #expect((error as? URLError)?.code == .timedOut) }
}

@Test func lockCannotSilentlyFallThroughToOnlineSearch() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = LyricsStore(providers: [], directory: dir)
    let track = TrackInfo(title: "Song", artist: "Artist", album: "", duration: 30)
    await #expect(throws: Error.self) { try await store.lyrics(for: track, forceRefresh: false, pinned: true) }
}

@Test func corruptMissingRecordDoesNotAbortBatch() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LyricsStore(providers: [], directory: dir)
    let track = TrackInfo(title: "Song", artist: "Artist", album: "", duration: 30)
    try await store.noteMissing(track)
    try Data("invalid".utf8).write(to: dir.appendingPathComponent(track.cacheKey + ".missing"))
    #expect(try await store.retryMissing().failed == 1)
}

@Test func changingSourcesStopsBatchBeforeNextTrack() async throws {
    actor Provider: LyricsProvider {
        let name = "probe"
        var calls = 0
        func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
            calls += 1
            try await Task.sleep(for: .milliseconds(100))
            return []
        }
    }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let provider = Provider()
    let store = LyricsStore(providers: [provider], directory: dir)
    for title in ["A", "B"] {
        try await store.noteMissing(TrackInfo(title: title, artist: "Artist", album: "", duration: 30))
    }
    let batch = Task { try await store.retryMissing() }
    for _ in 0..<100 {
        if await provider.calls > 0 { break }
        try await Task.sleep(for: .milliseconds(5))
    }
    store.sources.replace(with: [])
    await #expect(throws: CancellationError.self) { try await batch.value }
    #expect(await provider.calls == 1)
    #expect(try await store.summary().missing == 2)
}

@Test @MainActor func permissionFailureReachesMenuWhenNoPlayerIsActive() {
    let source = ScriptPlayerSource(.music)
    let hub = SourceHub([source])
    var message: String?
    hub.onChange = { message = $0.message }
    source.onChange?(PlaybackState(message: "需要自动化权限"))
    #expect(message == "需要自动化权限")
}

@Test @MainActor func temporarySnapshotFailureRecoversWithoutNotification() async throws {
    actor TemporaryFailure: PlayerIPC {
        var attempts = 0
        nonisolated func isRunning() -> Bool { true }
        func fetchSnapshot() throws -> PlayerSnapshot? {
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return PlayerSnapshot(
                title: "Song", artist: "A", album: "", duration: 120, position: 3,
                extraInfo: "", kindInfo: "")
        }
        func fetchDriftSample() -> PlayerDriftSample { .unavailable }
        func fetchPosition() -> TimeInterval? { nil }
    }
    let source = ScriptPlayerSource(.music, ipc: TemporaryFailure())
    var current: TrackInfo?
    source.onChange = { current = $0.track }
    source.triggerNotification(playerState: "Playing")
    defer { source.stop() }
    for _ in 0..<100 where current == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(current?.title == "Song")
}

@Test func validSpotifyHitSurvivesUnavailableIndex() async throws {
    let provider = AMLL { url in
        if url.path.contains("/spotify-lyrics/") {
            return Data(#"<tt><body><p begin="1s" end="3s">Hello</p></body></tt>"#.utf8)
        }
        throw URLError(.timedOut)
    }
    let song = TrackInfo(
        title: "Song", artist: "A", album: "", duration: 120, spotifyID: String(repeating: "A", count: 22))
    let candidates = try await provider.search(song, limit: 3)
    #expect(candidates.first?.isDirectIDMatch == true)
    #expect(candidates.first?.lyrics.lines.first?.text == "Hello")
}

@Test func partialDownloadKeepsSuccessfulCandidate() async throws {
    let values = try await concurrentCompactMap([1, 2, 3]) { n in
        if n == 2 { throw URLError(.timedOut) }
        return n
    }
    #expect(values == [1, 3])
}

@Test func invalidDataDoesNotReplaceLock() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LyricsStore(providers: [], directory: dir)
    let song = TrackInfo(title: "Song", artist: "A", album: "", duration: 120)
    let good = Lyrics(lines: LRCParser.parse("[00:01]Hello", duration: 120), source: "local", fetchedAt: Date())
    try await store.lock(good, for: song)
    var invalid = good
    invalid.lines[0].start = .infinity
    await #expect(throws: Error.self) { try await store.lock(invalid, for: song) }
    #expect(await store.isLocked(song))
    #expect(try await store.lyrics(for: song, forceRefresh: false, pinned: true)?.lines == good.lines)
    try await store.unlock(for: song)
    #expect(await !store.isLocked(song))
}

@Test func overlongLineAndOutOfRangeTimeAreRejected() {
    let long = String(repeating: "歌", count: 20_000)
    #expect(!LyricRanking.isValidSynced(LRCParser.parse("[00:01]" + long, duration: 10)))
    let line = Line(start: 1e30, end: 1e31, words: [Word(start: 1, end: 2, text: "a")])
    #expect(!LyricRanking.isValidSynced(Array(repeating: line, count: 5)))
}
