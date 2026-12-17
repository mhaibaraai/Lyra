import AppKit
import Foundation
import QuartzCore
import Testing

@testable import Lyra

@Test func japaneseKanjiPreservedUnderSimplifiedAndTraditionalModes() {
    var style = DesktopStyle()
    style.script = .simplified

    // Japanese lyrics containing Kana must not have their Kanji converted to Simplified Chinese (e.g. 葉->叶, 夢->梦, 愛->爱).
    let jpLine = Line(
        start: 0,
        end: 5,
        words: [
            Word(start: 0, end: 2, text: "夢ならば"),
            Word(start: 2, end: 5, text: "言葉"),
        ],
        translation: "如果是夢的話 言语"
    )
    let formatted = style.formatted(jpLine)
    #expect(formatted.text == "夢ならば言葉")
    #expect(style.convert("愛してる") == "愛してる")

    // Chinese translation (no Kana) must still convert to Simplified Chinese as configured.
    let sub = style.secondary(jpLine, nil) ?? ""
    #expect(style.convert(sub) == "如果是梦的话 言语")
}

@Test func emptyOrPlaceholderTranslationFallsBackToNextLine() {
    var style = DesktopStyle()
    style.rows = .auto
    let next = Line(start: 5, end: 9, words: [Word(start: 5, end: 9, text: "Next lyric")])

    let slashPlaceholder = Line(start: 0, end: 4, words: [Word(start: 0, end: 4, text: "Hello")], translation: "//")
    #expect(style.secondary(slashPlaceholder, next) == "Next lyric")

    let blankTranslation = Line(start: 0, end: 4, words: [Word(start: 0, end: 4, text: "Hello")], translation: "   ")
    #expect(style.secondary(blankTranslation, next) == "Next lyric")

    let noticeTranslation = Line(
        start: 0, end: 4, words: [Word(start: 0, end: 4, text: "Hello")], translation: "腾讯音乐享有本翻译作品的著作权")
    #expect(style.secondary(noticeTranslation, next) == "Next lyric")

    style.rows = .translation
    #expect(style.secondary(slashPlaceholder, next) == nil)
}

@Test @MainActor func karaokeAndCueAnimationsDoNotUseWrappingTimeOffset() {
    var style = DesktopStyle()
    style.karaoke = true
    let line = Line(
        start: 10,
        end: 16,
        words: [
            Word(start: 10, end: 13, text: "First "),
            Word(start: 13, end: 16, text: "second"),
        ]
    )
    let layer = KaraokeLineLayer()
    layer.configure(line, style: style, secondary: false, limit: 500, scale: 2, elapsed: 4.0, reduceMotion: false)

    func findAnimations(in root: CALayer) -> [CAAnimation] {
        var found: [CAAnimation] = []
        for key in root.animationKeys() ?? [] {
            if let anim = root.animation(forKey: key) { found.append(anim) }
        }
        if let mask = root.mask { found.append(contentsOf: findAnimations(in: mask)) }
        for sub in root.sublayers ?? [] { found.append(contentsOf: findAnimations(in: sub)) }
        return found
    }

    let sweepAnims = findAnimations(in: layer)
    #expect(!sweepAnims.isEmpty)
    // Using non-zero `timeOffset` with `beginTime = now` causes CoreAnimation to wrap modulo `duration`
    // during short-gap holds! Mid-line seeks must shift `beginTime` backward with `timeOffset == 0`.
    for anim in sweepAnims {
        #expect(anim.timeOffset == 0)
    }

    let cue = CueDotsLayer()
    cue.configure(style: style, scale: 2, total: 2.5, remaining: 1.0, reduceMotion: false)
    let cueAnims = findAnimations(in: cue)
    #expect(!cueAnims.isEmpty)
    for anim in cueAnims {
        #expect(anim.timeOffset == 0)
    }
}

@Test func timedTextSupportsMillisecondOffsetsAndZeroDurationPunctuation() throws {
    let xml = """
        <tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
        <p begin="1200ms" end="3500ms"><span begin="1200ms" end="2500ms">Hey</span><span begin="2500ms" end="2500ms">!</span></p>
        </div></body></tt>
        """
    let lines = try TimedText.parse(Data(xml.utf8))
    #expect(lines.count == 1)
    #expect(lines[0].text == "Hey!")
    #expect(abs(lines[0].start - 1.2) < 0.001)
    #expect(abs(lines[0].end - 3.5) < 0.001)
}

@Test func kuwoLRCXHandlesExtremeUntrustedIntegersWithoutOverflow() {
    let malicious =
        "[kuwo:071]\n[00:10.000]<9223372036854775807,9223372036854775807>Boom <-9223372036854775808,1>safe\n"
    let lines = KuwoLRCX.parse(malicious, duration: 30)
    #expect(lines.count <= 1)
}

@Test func urlCancelledDoesNotTripSourceCircuitBreaker() async throws {
    struct CancelledProvider: LyricsProvider {
        let name = "CancelledSource"
        func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
            throw URLError(.cancelled)
        }
    }

    let breaker = SourceCircuitBreaker(failureThreshold: 1, cooldown: 300)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LyricsStore(providers: [CancelledProvider()], directory: dir, breaker: breaker)
    let track = TrackInfo(title: "Song", artist: "Artist", album: "Album", duration: 180)

    _ = try? await store.sources.collectRanked(for: track, perProviderLimit: 1, useCircuitBreaker: true)
    #expect(await !breaker.isOpen(for: "CancelledSource"))
}

@Test func artistlessTrackStillScoresExactTitleAndDuration() {
    let track = TrackInfo(title: "夜に駆ける", artist: "", album: "", duration: 261)
    let hit = TrackMatch.metadataScore(
        track: track,
        candidateTitle: "夜に駆ける",
        candidateArtists: ["YOASOBI"],
        candidateAlbum: "THE BOOK",
        candidateDuration: 261
    )
    #expect(hit != nil)

    let wrong = TrackMatch.metadataScore(
        track: track,
        candidateTitle: "群青",
        candidateArtists: ["YOASOBI"],
        candidateAlbum: "THE BOOK",
        candidateDuration: 261
    )
    #expect(wrong == nil)
}

@Test func vibeSelectsKoreanTrackForKoreanSongsAndOriginalForForeignSongs() {
    let koreanTrack = TrackInfo(title: "밤양갱", artist: "비비", album: "", duration: 150)
    let kpopContents: [(languageType: String?, text: [String])] = [
        ("romanization", ["daldi dan bam yang gaeng"]),
        ("en", ["Sweet chestnut jelly"]),
        ("ko", ["달디달고 달디달고 달디단 밤양갱"]),
    ]
    #expect(Vibe.selectTrackTexts(from: kpopContents, for: koreanTrack) == ["달디달고 달디달고 달디단 밤양갱"])

    let englishTrack = TrackInfo(title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", duration: 200)
    let popContents: [(languageType: String?, text: [String])] = [
        ("ko", ["눈부신 불빛"]),
        ("en", ["I've been tryna call"]),
    ]
    #expect(Vibe.selectTrackTexts(from: popContents, for: englishTrack) == ["I've been tryna call"])
}

@Test func lyricsStoreBoundsMissingFilesAndUnlockRemovesLocalLock() async throws {
    struct EmptyProvider: LyricsProvider {
        let name = "Empty"
        func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] { [] }
    }

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LyricsStore(
        providers: [EmptyProvider()],
        directory: dir,
        maxAutomaticCacheEntries: 10,
        maxMissingEntries: 2
    )

    for i in 1...4 {
        let track = TrackInfo(title: "Missing \(i)", artist: "Artist", album: "", duration: 180)
        _ = try? await store.lyrics(for: track, forceRefresh: false)
    }
    let missingFiles = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        .filter { $0.lastPathComponent.hasSuffix(".missing") }
    #expect(missingFiles.count <= 2)

    let pinnedTrack = TrackInfo(title: "Pinned", artist: "Artist", album: "", duration: 180)
    let sample = Lyrics(
        lines: [Line(start: 0, end: 5, words: [Word(start: 0, end: 5, text: "Locked line")])],
        source: "本地文件",
        fetchedAt: Date()
    )
    try await store.lock(sample, for: pinnedTrack)
    let lockURL = dir.appendingPathComponent(pinnedTrack.cacheKey + ".local.json")
    #expect(FileManager.default.fileExists(atPath: lockURL.path))
    #expect(try await store.lyrics(for: pinnedTrack, forceRefresh: false, pinned: true)?.source == "本地文件")

    try await store.unlock(for: pinnedTrack)
    #expect(!FileManager.default.fileExists(atPath: lockURL.path))
    #expect(await store.cachedLyrics(for: pinnedTrack) == nil)
}

@Test @MainActor func scriptPlayerSourceDetectsSilentPauseAndTrackSwitchDuringDriftCheck() async throws {
    final class MockIPC: PlayerIPC, @unchecked Sendable {
        private let lock = NSLock()
        private var _snapshot: PlayerSnapshot?
        private var _drift: PlayerDriftSample = .notPlaying(position: nil)
        private var _position: TimeInterval?

        func set(snapshot: PlayerSnapshot?, drift: PlayerDriftSample, position: TimeInterval? = nil) {
            lock.withLock {
                _snapshot = snapshot
                _drift = drift
                _position = position
            }
        }

        func isRunning() -> Bool { true }
        func fetchSnapshot() async -> PlayerSnapshot? { lock.withLock { _snapshot } }
        func fetchDriftSample() async -> PlayerDriftSample { lock.withLock { _drift } }
        func fetchPosition() async -> TimeInterval? { lock.withLock { _position } }
    }

    let ipc = MockIPC()
    let snapA = PlayerSnapshot(
        title: "Track A", artist: "Artist A", album: "", duration: 180_000, position: 10, extraInfo: "", kindInfo: "")
    let snapB = PlayerSnapshot(
        title: "Track B", artist: "Artist B", album: "", duration: 200_000, position: 1, extraInfo: "", kindInfo: "")
    ipc.set(snapshot: snapA, drift: .playing(position: 10.2, title: "Track A"), position: 10)

    let source = ScriptPlayerSource(.spotify, ipc: ipc)
    var events: [PlaybackState] = []
    source.onChange = { events.append($0) }
    source.triggerNotification(playerState: "Playing")

    for _ in 0..<40 where events.isEmpty {
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    #expect(events.last?.track?.title == "Track A")

    // Silent track change (no distributed notification fired) caught by drift check.
    ipc.set(snapshot: snapB, drift: .playing(position: 1.0, title: "Track B"), position: 1.0)
    source.triggerDriftCheck()
    for _ in 0..<40 where events.last?.track?.title != "Track B" {
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    #expect(events.last?.track?.title == "Track B")

    let sameName = PlayerSnapshot(
        title: "Track B", artist: "Artist C", album: "", duration: 200, position: 1, extraInfo: "", kindInfo: "")
    ipc.set(snapshot: sameName, drift: .playing(position: 1, title: "Track B", artist: "Artist C"))
    source.triggerDriftCheck()
    for _ in 0..<40 where events.last?.track?.artist != "Artist C" {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(events.last?.track?.artist == "Artist C")

    // Silent pause (with position) caught by drift check.
    ipc.set(snapshot: nil, drift: .notPlaying(position: 12.0), position: 12.0)
    source.triggerDriftCheck()
    for _ in 0..<40 where events.last?.status == .playing {
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    #expect(events.last?.status == .paused)
    source.stop()
}
