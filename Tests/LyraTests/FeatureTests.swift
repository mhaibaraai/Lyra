import Foundation
import Testing

@testable import Lyra

@Test func timedText() throws {
    let xml = """
        <tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
        <p begin="00:01.20" end="3s"><span begin="1.2s" end="2s">Good</span> <span begin="2s" end="3s">day</span><span ttm:role="x-translation" xml:lang="zh-CN">你好</span></p>
        <p begin="00:00:04.500" end="6s">Next</p></div></body></tt>
        """
    let lines = try TimedText.parse(Data(xml.utf8))
    #expect(lines.map(\.text) == ["Good day", "Next"])
    #expect(lines.first?.translation == "你好")
    #expect(lines.first?.words.map(\.start) == [1.2, 2])
    #expect(lines.last?.start == 4.5)
    #expect(throws: Error.self) { try TimedText.parse(Data("<!DOCTYPE tt><tt/>".utf8)) }
}

private let live = TrackInfo(title: "匆匆那年 - Live", artist: "古巨基", album: "现场", duration: 258.509)

@Test func versionMatching() {
    #expect(live.score(title: "匆匆那年 (Live)", artists: ["古巨基"], album: "", duration: 258.508) != nil)
    #expect(live.score(title: "匆匆那年 (Live)", artists: ["古巨基"], album: "", duration: 274) == nil)
    #expect(live.score(title: "匆匆那年", artists: ["古巨基"], album: "", duration: 258) == nil)
    #expect(live.score(title: "匆匆那年 (Live)", artists: ["其他"], album: "", duration: 258) == nil)
}

@Test func embeddedFirst() async throws {
    var track = live
    track.embedded = "[00:00.00]Local"
    let store = LyricsStore(providers: [])
    let result = try await store.lyrics(for: track, forceRefresh: false)
    #expect(result?.source == "Apple Music")
    #expect(result?.lines.first?.text == "Local")
}

@Test func wordTranslation() throws {
    let data = Data(
        #"{"code":200,"yrc":{"lyric":"[1000,900](1000,400,0)第(1400,500,0)一"},"tlyric":{"lyric":"[00:01.10]First"}}"#
            .utf8)
    let lyrics = try #require(try NetEase().parse(data, duration: 3))
    #expect(lyrics.isWordSynced)
    #expect(lyrics.lines.first?.text == "第一")
    #expect(lyrics.lines.first?.translation == "First")
    #expect(lyrics.lines.first?.words.last?.end == 1.9)
}

@Test func localLock() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("test.lrc")
    try "[00:00.00]Local".write(to: file, atomically: true, encoding: .utf8)
    let store = LyricsStore(providers: [], directory: dir)
    _ = try await store.pin(file, track: live)
    var track = live
    track.embedded = "[00:00.00]Apple"
    let locked = try await store.lyrics(for: track, forceRefresh: false, pinned: true)
    #expect(locked?.lines.first?.text == "Local")
    let automatic = try await store.lyrics(for: track, forceRefresh: false)
    #expect(automatic?.lines.first?.text == "Apple")
}

private actor SampleProvider: LyricsProvider {
    nonisolated let name = "LocalTest"
    private(set) var calls = 0
    func fetch(_ track: TrackInfo) async throws -> Lyrics? {
        calls += 1
        let lines = LRCParser.parse("[00:01]Hello", duration: track.duration)
        return Lyrics(lines: lines, source: name, fetchedAt: Date())
    }
}

@Test func cacheAndOffline() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let sample = SampleProvider()
    let store = LyricsStore(providers: [sample], directory: dir)
    var track = live
    track.embedded = "Unsynced"
    _ = try await store.lyrics(for: track, forceRefresh: false)
    _ = try await store.lyrics(for: track, forceRefresh: false)
    #expect(await sample.calls == 1)
    let offline = LyricsStore(providers: [], directory: dir)
    let result = try await offline.lyrics(for: track, forceRefresh: false)
    #expect(result?.source == sample.name)
    track.duration += 16
    let other = try await offline.lyrics(for: track, forceRefresh: false)
    #expect(other == nil)
}

@Test func lineFallback() throws {
    let data = Data(#"{"code":200,"yrc":{"lyric":"invalid"},"lrc":{"lyric":"[00:00.00]Hello"}}"#.utf8)
    let result = try NetEase().parse(data, duration: 5)
    #expect(result?.lines.first?.text == "Hello")
    #expect(result?.isWordSynced == false)
    #expect(throws: Error.self) { try NetEase().parse(Data(#"{"code":500}"#.utf8), duration: 5) }
}
