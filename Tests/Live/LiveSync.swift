import AppKit

@main
@MainActor
enum LiveSync {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            guard let player = Player(rawValue: CommandLine.arguments.last ?? "") else { exit(2) }
            do {
                try await verify(player)
                exit(0)
            } catch {
                print("检查失败", error.localizedDescription)
                exit(1)
            }
        }
        app.run()
    }

    static func verify(_ player: Player) async throws {
        let source = ScriptPlayerSource(player)
        let engine = Engine(source: source)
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
            if engine.track != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let track = engine.track else {
            print("未读到正在播放的歌曲")
            exit(1)
        }
        print(player.rawValue, "时长", track.duration, "位置", latest.clock.position())

        for _ in 0..<100 {
            if engine.lyrics != nil, engine.overlay.isVisible { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        if engine.desktop.style.announce {
            try await Task.sleep(for: .seconds(LyricSchedule.announceDuration + 0.1))
        }
        guard let lyrics = engine.lyrics, engine.track == track else {
            print("没有同步歌词或歌曲已切换")
            exit(1)
        }
        print("来源", lyrics.source, "逐字", lyrics.isWordSynced)
        guard !lyrics.lines.isEmpty else {
            print("没有同步歌词")
            exit(1)
        }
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
            guard let position = await reader.fetchPosition(), engine.track == track, state().status == .playing else {
                print("播放状态已改变或无法读取进度")
                exit(1)
            }
            let latest = state()
            let time = position + engine.currentOffset - engine.output.delay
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
        guard matches == 24, displayed.count >= 2, maxDrift <= PlaybackClock.driftTolerance else { exit(1) }
    }
}
