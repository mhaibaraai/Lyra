import AppKit
import Testing

@testable import Lyra

private let livePlayerID = ProcessInfo.processInfo.environment["LYRA_LIVE_PLAYER"]

@Test(.enabled(if: livePlayerID != nil))
@MainActor func verifyLivePlayback() async throws {
    let player = try #require(livePlayerID.flatMap(Player.init(rawValue:)))
    _ = NSApplication.shared
    try await LiveSync.verify(player)
}

@MainActor
private enum LiveSync {
    static func verify(_ player: Player) async throws {
        let source = ScriptPlayerSource(player)
        let engine = Engine(source: source)
        // The test runner has separate defaults. Do not change the user's overlay preference.
        engine.overlay.enabled = true
        var latest = PlaybackState()
        let receive = source.onChange
        source.onChange = {
            print("event", $0.status, $0.clock.anchorPosition)
            latest = $0
            receive?($0)
        }
        engine.start()
        defer {
            source.stop()
            engine.overlay.hide()
        }

        // Wait up to 3 seconds for the asynchronous AppleScriptRunner snapshot to arrive.
        for _ in 0..<30 {
            if engine.track != nil || latest.notice != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let track = try #require(engine.track, "未读到歌曲，检查自动化权限")
        try #require(latest.status == .playing, "请先播放一首带同步歌词的歌曲")
        print(player.rawValue, "时长", track.duration, "位置", latest.clock.position())

        for _ in 0..<100 {
            if engine.lyrics != nil || engine.track != track { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        try #require(engine.track == track, "歌曲已切换")
        let lyrics = try #require(engine.lyrics, "没有同步歌词")
        print("来源", lyrics.source, "逐字", lyrics.isWordSynced)
        try #require(!lyrics.lines.isEmpty, "没有同步歌词")
        try #require(engine.overlay.isVisible, "当前歌词窗口隐藏，请在有歌词的片段中验证")
        try await sample(player, engine, lyrics, track) { latest }
    }

    private static func sample(
        _ player: Player, _ engine: Engine, _ lyrics: Lyrics, _ track: TrackInfo, state: () -> PlaybackState
    ) async throws {
        let reader = AppleScriptRunner(player: player)
        var displayed = Set<Int>()
        var maxDrift = 0.0
        var matches = 0
        for _ in 0..<24 {
            try await Task.sleep(for: .milliseconds(500))
            let position = try #require(await reader.fetchPosition(), "无法读取进度")
            try #require(engine.track == track && state().status == .playing, "播放状态已改变")
            let latest = state()
            let time = engine.timeline.lyricTime(at: position)
            let decision = LyricSchedule.decide(at: time, in: lyrics.lines)
            let canvas =
                NSApp.windows.compactMap { $0 as? OverlayPanel }.first(where: { $0.isVisible })?
                .contentView as? LyricCanvas
            let text = canvas?.activeMainText
            let expected: String?
            switch decision.presentation {
            case .lyric(let idx, _, _):
                expected = engine.desktop.style.formatted(lyrics.lines[idx]).text
            case .cue, .hidden:
                expected = nil
            }
            maxDrift = max(maxDrift, abs(latest.clock.position() - position))
            if text == expected {
                matches += 1
            } else {
                let actual = lyrics.lines.indices.filter {
                    engine.desktop.style.formatted(lyrics.lines[$0]).text == text
                }
                print("换行不匹配", time, decision.presentation, "实际行号", actual, "下次切换", decision.nextWake ?? -1)
            }
            if case .lyric(let idx, _, _) = decision.presentation { displayed.insert(idx) }
        }
        print("匹配", matches, "/24 行号", displayed.sorted(), "最大时钟偏差", maxDrift)
        #expect(matches == 24)
        #expect(displayed.count >= 2)
        #expect(maxDrift <= PlaybackClock.driftTolerance)
    }
}

@Test(.enabled(if: livePlayerID != nil))
@MainActor func verifyLivePlaybackArtwork() async throws {
    let player = try #require(livePlayerID.flatMap(Player.init(rawValue:)))
    _ = NSApplication.shared
    let source = ScriptPlayerSource(player)
    let ipc = AppleScriptRunner(player: player)
    let snapshot = try await ipc.fetchSnapshot()
    if let artwork = await source.fetchArtwork() {
        switch artwork {
        case .data(let bytes):
            #expect(player == .music)
            #expect(ArtworkLoader.decode(bytes) != nil)
            print("已读取本地封面")
        case .url(let url):
            #expect(player == .spotify)
            #expect(ArtworkLoader.isAllowedArtworkURL(url))
            print("已读取远程封面地址")
        }
        return
    }
    guard let snapshot else {
        print("当前未在播放，跳过封面验证")
        return
    }
    let track = TrackInfo(
        title: snapshot.title, artist: snapshot.artist, album: snapshot.album, duration: snapshot.duration
    )
    let url = try #require(await ITunesArtwork.lookup(for: track), "iTunes 兜底未找到封面")
    #expect(ArtworkLoader.isAllowedArtworkURL(url))
    let data = try await ArtworkLoader.defaultDownload(url)
    let decoded = try #require(ArtworkLoader.decode(data), "封面解码失败")
    print("已通过 iTunes 兜底读取封面", url.absoluteString, "\(decoded.cgImage.width)x\(decoded.cgImage.height)")
}
