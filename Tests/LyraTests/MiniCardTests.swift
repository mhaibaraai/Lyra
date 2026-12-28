import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Lyra

private func makeSolidPNG(width: Int = 32, height: Int = 32, r: UInt8, g: UInt8, b: UInt8) throws -> Data {
    let bytesPerRow = width * 4
    let ctx = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    ctx.setFillColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let cgImage = try #require(ctx.makeImage())
    let out = NSMutableData()
    let dest = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, cgImage, nil)
    #expect(CGImageDestinationFinalize(dest))
    return out as Data
}

@Test func miniCardLayoutRespondsToWindowGeometry() {
    #expect(MiniCardLayout.resolve(for: CGSize(width: 300, height: 300)) == .coverOnly)
    #expect(MiniCardLayout.resolve(for: CGSize(width: 300, height: 360)) == .coverOnly)
    #expect(!MiniCardLayout.resolve(for: CGSize(width: 240, height: 260)).showsLyrics)

    let tall = MiniCardLayout.resolve(for: CGSize(width: 300, height: 520))
    #expect(tall == .verticalSplit(coverSide: 300))
    #expect(tall.showsLyrics)

    // When slightly taller than threshold, cover height shrinks to guarantee at least 120pt for lyrics.
    let mediumTall = MiniCardLayout.resolve(for: CGSize(width: 300, height: 380))
    #expect(mediumTall == .verticalSplit(coverSide: 260))

    let wide = MiniCardLayout.resolve(for: CGSize(width: 580, height: 300))
    #expect(wide == .horizontalSplit(coverSide: 300))
    #expect(wide.showsLyrics)

    let compactWide = MiniCardLayout.resolve(for: CGSize(width: 440, height: 300))
    #expect(compactWide == .horizontalSplit(coverSide: 240))
}

@Test func miniCardLyricLogicAndFormatting() {
    let lines = [
        Line(
            start: 5, end: 10,
            words: [
                Word(start: 5, end: 7, text: "Hello "),
                Word(start: 7, end: 10, text: "world"),
            ]
        ),
        Line(start: 15, end: 20, words: [Word(start: 15, end: 20, text: "Second line")]),
    ]

    #expect(MiniCardLogic.activeLineIndex(at: 2, in: lines) == nil)
    #expect(MiniCardLogic.activeLineIndex(at: 5, in: lines) == 0)
    #expect(MiniCardLogic.activeLineIndex(at: 12, in: lines) == 0)
    #expect(MiniCardLogic.activeLineIndex(at: 16, in: lines) == 1)
    #expect(MiniCardLogic.activeLineIndex(at: .nan, in: lines) == nil)

    #expect(MiniCardLogic.wordProgress(for: lines[0], at: 4) == 0)
    #expect(MiniCardLogic.wordProgress(for: lines[0], at: 10.5) == 1)
    let mid = MiniCardLogic.wordProgress(for: lines[0], at: 7)
    #expect(abs(mid - 6.0 / 11.0) < 0.01)

    let now = Date(timeIntervalSince1970: 1000)
    #expect(MiniCardLogic.shouldAutoScroll(now: now, lastManualScroll: nil))
    #expect(!MiniCardLogic.shouldAutoScroll(now: now, lastManualScroll: now.addingTimeInterval(-2.0)))
    #expect(MiniCardLogic.shouldAutoScroll(now: now, lastManualScroll: now.addingTimeInterval(-4.1)))

    #expect(MiniCardLogic.formatTime(0) == "0:00")
    #expect(MiniCardLogic.formatTime(65.8) == "1:05")
    #expect(MiniCardLogic.formatTime(-5) == "0:00")
    #expect(MiniCardLogic.formatTime(.nan) == "0:00")
    #expect(MiniCardLogic.formatRemaining(60, duration: 185) == "-2:05")
    #expect(MiniCardLogic.formatRemaining(200, duration: 185) == "-0:00")
    #expect(MiniCardLogic.formatRemaining(.infinity, duration: 185) == "-0:00")
}

@Test func playerCommandSeekClamping() {
    #expect(PlayerCommand.clampedSeek(-12) == 0)
    #expect(PlayerCommand.clampedSeek(42.5) == 42.5)
    #expect(PlayerCommand.clampedSeek(TimedText.maxSeconds + 500) == TimedText.maxSeconds)
    #expect(PlayerCommand.clampedSeek(.nan) == nil)
    #expect(PlayerCommand.clampedSeek(.infinity) == nil)
}

@Test func artworkLoaderValidatesURLsDecodesPaletteAndEnforcesLRU() async throws {
    #expect(ArtworkLoader.isAllowedArtworkURL(URL(string: "https://i.scdn.co/image/abc")!))
    #expect(ArtworkLoader.isAllowedArtworkURL(URL(string: "https://mosaic.scdn.co/640/xyz")!))
    #expect(ArtworkLoader.isAllowedArtworkURL(URL(string: "https://image-cdn-ak.spotifycdn.com/image/123")!))
    #expect(ArtworkLoader.isAllowedArtworkURL(URL(string: "https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg")!))
    #expect(!ArtworkLoader.isAllowedArtworkURL(URL(string: "http://i.scdn.co/image/abc")!))
    #expect(!ArtworkLoader.isAllowedArtworkURL(URL(string: "http://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg")!))
    #expect(!ArtworkLoader.isAllowedArtworkURL(URL(string: "https://evil.example.com/image.jpg")!))
    #expect(!ArtworkLoader.isAllowedArtworkURL(URL(string: "https://scdn.co.evil.example/image.jpg")!))
    #expect(!ArtworkLoader.isAllowedArtworkURL(URL(string: "https://mzstatic.com.evil.example/image.jpg")!))

    let lightPNG = try makeSolidPNG(r: 235, g: 238, b: 242)
    let darkPNG = try makeSolidPNG(r: 24, g: 28, b: 36)

    let lightDecoded = try #require(ArtworkLoader.decode(lightPNG))
    #expect(lightDecoded.palette.prefersDarkText)
    let darkDecoded = try #require(ArtworkLoader.decode(darkPNG))
    #expect(!darkDecoded.palette.prefersDarkText)

    actor Counter {
        var fetchCalls = 0
        var downloadCalls = 0
        func incFetch() { fetchCalls += 1 }
        func incDownload() { downloadCalls += 1 }
    }
    let counter = Counter()
    let loader = ArtworkLoader(maxEntries: 2) { _ in
        await counter.incDownload()
        return darkPNG
    }

    let offline = await loader.load(for: "offline", allowRemote: false) {
        .url(URL(string: "https://i.scdn.co/image/cover")!)
    }
    #expect(offline == nil)
    #expect(await counter.downloadCalls == 0)
    // Cache hit avoids redundant IPC fetch.
    let first = await loader.load(for: "k1", allowRemote: false) {
        await counter.incFetch()
        return .data(lightPNG)
    }
    #expect(first != nil)
    let cached = await loader.load(for: "k1", allowRemote: false) {
        await counter.incFetch()
        return .data(lightPNG)
    }
    #expect(cached != nil)
    #expect(await counter.fetchCalls == 1)

    // Disallowed remote URL never triggers download.
    let rejected = await loader.load(for: "bad", allowRemote: true) {
        .url(URL(string: "https://untrusted.example.com/a.png")!)
    }
    #expect(rejected == nil)
    #expect(await counter.downloadCalls == 0)

    // Allowed Spotify URL downloads and caches; exceeding maxEntries evicts oldest ("k1").
    let remote = await loader.load(for: "k2", allowRemote: true) {
        .url(URL(string: "https://i.scdn.co/image/cover")!)
    }
    #expect(remote != nil)
    #expect(await counter.downloadCalls == 1)

    _ = await loader.load(for: "k3", allowRemote: false) { .data(darkPNG) }
    #expect(await loader.cached(for: "k1") == nil)
    #expect(await loader.cached(for: "k2") != nil)
    #expect(await loader.cached(for: "k3") != nil)
}

@MainActor
private final class SpyPlayerSource: PlayerSource {
    var onChange: ((PlaybackState) -> Void)?
    var artwork: PlayerArtwork?
    var artworkRequests = 0
    var commands: [PlayerCommand] = []

    func start() {}
    func stop() {}

    func fetchArtwork() async -> PlayerArtwork? {
        artworkRequests += 1
        return artwork
    }

    func perform(_ command: PlayerCommand) async {
        commands.append(command)
    }

    func emit(_ state: PlaybackState) {
        onChange?(state)
    }
}

@Test @MainActor func sourceHubRoutesControlsAndArtworkToActivePlayer() async throws {
    let music = SpyPlayerSource()
    let spotify = SpyPlayerSource()
    let pngA = try makeSolidPNG(r: 200, g: 40, b: 40)
    let pngB = try makeSolidPNG(r: 40, g: 40, b: 200)
    music.artwork = .data(pngA)
    spotify.artwork = .data(pngB)

    let hub = SourceHub([music, spotify])
    let trackA = TrackInfo(title: "Track A", artist: "Artist A", album: "Album A", duration: 180)
    let trackB = TrackInfo(title: "Track B", artist: "Artist B", album: "Album B", duration: 200)

    music.emit(PlaybackState(status: .playing, track: trackA, player: .music))
    #expect(await hub.fetchArtwork() == .data(pngA))
    await hub.perform(.nextTrack)
    #expect(music.commands == [.nextTrack])
    #expect(spotify.commands.isEmpty)

    spotify.emit(PlaybackState(status: .playing, track: trackB, player: .spotify))
    #expect(await hub.fetchArtwork() == .data(pngB))
    await hub.perform(.seek(30))
    #expect(spotify.commands == [.seek(30)])

    // Pausing Spotify keeps it as the active target for play/pause when Music is also paused.
    music.emit(PlaybackState(status: .paused, track: trackA, player: .music))
    spotify.emit(PlaybackState(status: .paused, track: trackB, player: .spotify))
    await hub.perform(.togglePlayPause)
    #expect(spotify.commands == [.seek(30), .togglePlayPause])
}

@Test @MainActor func engineFetchesArtworkOnlyWhenMiniCardVisibleAndPreservesKanji() async throws {
    let spy = SpyPlayerSource()
    let png = try makeSolidPNG(r: 80, g: 120, b: 180)
    spy.artwork = .data(png)
    let loader = ArtworkLoader(maxEntries: 4)
    let engine = Engine(source: spy, artworkLoader: loader)
    engine.overlay.enabled = false

    let track = TrackInfo(
        title: "Night", artist: "Singer", album: "Album", duration: 180, embedded: "[00:01]First\n[00:30]Second")
    spy.emit(PlaybackState(status: .playing, track: track, player: .music))

    for _ in 0..<40 where engine.track == nil {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(engine.track?.title == "Night")
    // Mini card is closed: zero artwork IPC fetches should occur.
    #expect(spy.artworkRequests == 0)
    #expect(engine.miniCardModel.artwork == nil)

    #expect(engine.miniCardModel.track == nil)
    // Opening the mini card triggers on-demand artwork loading.
    engine.isMiniCardVisible = true
    for _ in 0..<40 where engine.miniCardModel.artwork == nil {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(spy.artworkRequests == 1)
    #expect(engine.miniCardModel.artwork != nil)

    // Forwarding playback commands through Engine reaches the player source.
    engine.togglePlayPause()
    engine.seek(to: 45)
    for _ in 0..<40 where spy.commands.count < 2 {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(spy.commands.contains(.togglePlayPause))
    #expect(spy.commands.contains(.seek(45)))

    var next = track
    next.title = "Day"
    spy.emit(.init(status: .playing, track: next, player: .music))
    #expect(engine.miniCardModel.artwork == nil)
    engine.isMiniCardVisible = false
    spy.emit(.init())

    // Script conversion on MiniCardModel preserves Japanese Kanji while converting Chinese.
    engine.miniCardModel.script = .simplified
    #expect(engine.miniCardModel.displayText("夢ならば言葉") == "夢ならば言葉")
    #expect(engine.miniCardModel.displayText("風吹過夏夜") == "风吹过夏夜")
}

@Test @MainActor func miniCardLyricsBackdropDoesNotInflateLayoutBeyondContainer() throws {
    let model = MiniCardModel()
    model.track = TrackInfo(title: "Test", artist: "Artist", album: "Album", duration: 180)
    model.lines = [Line(start: 0, end: 5, words: [Word(start: 0, end: 5, text: "Line one")])]
    let largePNG = try makeSolidPNG(width: 600, height: 600, r: 120, g: 140, b: 180)
    let decoded = try #require(ArtworkLoader.decode(largePNG))
    model.artwork = decoded

    let view = MiniCardLyricsView(
        model: model,
        panelWidth: 280,
        onSeek: { _ in },
        onSearch: {},
        onImport: {}
    )
    let hosting = NSHostingView(rootView: view)
    hosting.frame = NSRect(x: 0, y: 0, width: 280, height: 220)
    hosting.layoutSubtreeIfNeeded()

    // Background blurred artwork must never push the lyrics panel's intrinsic height to 600pt
    // and shove the top artwork/toolbar out of vertical-split windows.
    #expect(hosting.fittingSize.height <= 260)
    #expect(hosting.fittingSize.width <= 320)
}

@Test @MainActor func scriptPlayerSourceRecoversLateLaunchAndBufferedStart() async throws {
    final class LateSpotifyIPC: PlayerIPC, @unchecked Sendable {
        private let lock = NSLock()
        private var _running = false
        private var _snapshot: PlayerSnapshot?
        private var _drift: PlayerDriftSample = .notPlaying(position: nil)
        private var _emptyOnce = false

        func setState(running: Bool, snapshot: PlayerSnapshot?, drift: PlayerDriftSample, emptyOnce: Bool = false) {
            lock.withLock {
                _running = running
                _snapshot = snapshot
                _drift = drift
                _emptyOnce = emptyOnce
            }
        }

        func isRunning() -> Bool { lock.withLock { _running } }

        func fetchSnapshot() async throws -> PlayerSnapshot? {
            lock.withLock {
                if _emptyOnce {
                    _emptyOnce = false
                    return nil
                }
                return _snapshot
            }
        }

        func fetchDriftSample() async -> PlayerDriftSample { lock.withLock { _drift } }
        func fetchPosition() async -> TimeInterval? { nil }
    }

    let ipc = LateSpotifyIPC()
    let source = ScriptPlayerSource(.spotify, ipc: ipc, idleProbeInterval: 0.05)
    var latest: PlaybackState?
    source.onChange = { latest = $0 }
    defer { source.stop() }

    // 1. Player launches after Lyra started and begins playing without emitting a distributed notification.
    let snap = PlayerSnapshot(
        title: "The Fate of Ophelia", artist: "Taylor Swift", album: "The Life of a Showgirl",
        duration: 226_074, position: 2.0, extraInfo: "spotify:track:31TXxq8gfgYyrYClnYY48m", kindInfo: "")
    ipc.setState(running: true, snapshot: nil, drift: .notPlaying(position: nil))
    source.syncIfNeeded()
    try await Task.sleep(for: .milliseconds(40))
    #expect(latest?.track == nil)

    ipc.setState(running: true, snapshot: snap, drift: .playing(position: 2.0, title: snap.title))
    for _ in 0..<40 where latest?.track?.title != snap.title {
        try await Task.sleep(for: .milliseconds(25))
    }
    #expect(latest?.track?.title == "The Fate of Ophelia")
    #expect(latest?.status == .playing)

    // 2. Receiving a Playing notification while the player is still buffering retries instead of dropping silently.
    let snap2 = PlayerSnapshot(
        title: "August", artist: "Taylor Swift", album: "folklore",
        duration: 261_000, position: 1.0, extraInfo: "spotify:track:3hUxzQpSfdDqwM3ZTFQY0K", kindInfo: "")
    ipc.setState(running: true, snapshot: snap2, drift: .playing(position: 1.0, title: snap2.title), emptyOnce: true)
    source.triggerNotification(playerState: "Playing")
    for _ in 0..<60 where latest?.track?.title != snap2.title {
        try await Task.sleep(for: .milliseconds(25))
    }
    #expect(latest?.track?.title == "August")
}

@Test func appleScriptExecutorSerializesConcurrentScriptsWithoutCrossTalk() async {
    let executor = AppleScriptExecutor()
    for _ in 0..<15 {
        async let first = executor.run(cacheKey: "test.alpha", source: #"return "alpha""#)
        async let second = executor.run(cacheKey: "test.beta", source: #"return "beta""#)
        let (a, b) = await (first, second)
        #expect(a.errorCode == nil)
        #expect(b.errorCode == nil)
        #expect(a.descriptor?.stringValue == "alpha")
        #expect(b.descriptor?.stringValue == "beta")
    }
}

@Test @MainActor func statusMenuTruncatesLongTrackTitlesWithinMaxWidth() {
    let font = NSFont.menuFont(ofSize: 0)
    let shortTitle = "如愿 — 王菲"
    #expect(StatusItemController.truncateMenuText(shortTitle, maxWidth: 230, font: font) == shortTitle)

    let longTitle = #"陪你度過漫長歲月 - "陪安東尼度過漫長歲月"電影主題曲 — 陳奕迅"#
    let truncated = StatusItemController.truncateMenuText(longTitle, maxWidth: 230, font: font)
    #expect(truncated.hasSuffix("…"))
    #expect(truncated.count < longTitle.count)
    let measured = ceil((truncated as NSString).size(withAttributes: [.font: font]).width)
    #expect(measured <= 230)
}

@Test @MainActor func backgroundPauseCannotReplaceForegroundPausedTrack() async {
    let a = SpyPlayerSource()
    let b = SpyPlayerSource()
    let hub = SourceHub([a, b])
    var latest: PlaybackState?
    hub.onChange = { latest = $0 }
    let first = TrackInfo(title: "A", artist: "", album: "", duration: 120)
    let second = TrackInfo(title: "B", artist: "", album: "", duration: 120)
    a.emit(.init(status: .playing, track: first))
    a.emit(.init(status: .paused, track: first))
    b.emit(.init(status: .playing, track: second))
    b.emit(.init(status: .paused, track: second))
    a.emit(.init(status: .paused, track: first))
    await hub.perform(.togglePlayPause)
    #expect(latest?.track == second)
    #expect(b.commands == [.togglePlayPause])
    b.emit(.init())
    #expect(latest?.track == first)
}

@Test @MainActor func lineSeekUsesTheSameTimelineAsHighlighting() {
    let model = MiniCardModel()
    model.track = TrackInfo(title: "Test", artist: "", album: "", duration: 100)
    model.timeline = LyricTimeline(songOffset: -0.3, outputDelay: 0.2)
    let position = model.seekPosition(forLyric: 12)
    #expect(position == 12.5)
    model.clock = .init(anchorPosition: position)
    #expect(model.lyricPosition() == 12)
    #expect(model.seekPosition(forLyric: 100) == 100)
    model.timeline = LyricTimeline(songOffset: 2, outputDelay: 0.2)
    #expect(model.seekPosition(forLyric: 0) == 0)
}

@Test @MainActor func captureRestoresOnlyAnOpenCard() {
    let engine = Engine(source: SpyPlayerSource())
    let card = MiniCardController(engine: engine)
    var style = DesktopStyle()
    style.hideOnCapture = true
    defer { card.close() }
    card.applyStyle(style, capturing: true)
    card.applyStyle(style, capturing: false)
    #expect(!engine.isMiniCardVisible)
    card.show()
    card.applyStyle(style, capturing: true)
    #expect(card.isOpen)
    #expect(!engine.isMiniCardVisible)
    card.applyStyle(style, capturing: false)
    #expect(engine.isMiniCardVisible)
    style.hideOnCapture = false
    card.applyStyle(style, capturing: true)
    #expect(engine.isMiniCardVisible)
    style.hideOnCapture = true
    card.applyStyle(style, capturing: true)
    card.close()
    card.applyStyle(style, capturing: false)
    #expect(!card.isOpen)
    #expect(!engine.isMiniCardVisible)
}

@Test @MainActor func artworkAccessFollowsSourceChangesWithoutChangingSongs() async throws {
    actor Downloads {
        var count = 0
        func record() { count += 1 }
    }
    let downloads = Downloads()
    let spy = SpyPlayerSource()
    spy.artwork = .url(try #require(URL(string: "https://i.scdn.co/image/test")))
    let data = try makeSolidPNG(r: 50, g: 90, b: 150)
    let loader = ArtworkLoader { _ in
        await downloads.record()
        return data
    }
    let card = MiniCardPresenter(source: spy, loader: loader, allowRemote: false)
    card.model.isVisible = true
    let track = TrackInfo(title: "Test", artist: "Test", album: "", duration: 90)
    let state = PlaybackState(status: .paused, track: track, clock: .init(anchorPosition: 15), player: .spotify)
    let lines = LRCParser.parse("[00:00]First\n[00:10]\n[00:13]Second", duration: 90)
    card.setLyrics(Lyrics(lines: lines, source: "Test", fetchedAt: Date()))
    card.update(state, timeline: .init(), style: .init(), status: "test")
    for _ in 0..<50 where card.model.artworkTrackKey == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(card.model.lines.count == 2)
    #expect(card.model.activeIndex == 1)
    #expect(card.model.artwork == nil)
    #expect(await downloads.count == 0)
    card.setRemoteAccess(true)
    for _ in 0..<50 where card.model.artwork == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(card.model.artwork != nil)
    #expect(await downloads.count == 1)
    card.hide()
    card.setRemoteAccess(false)
    card.update(state, timeline: .init(), style: .init(), status: "test")
    #expect(card.model.track == nil)
    #expect(card.model.lines.isEmpty)
    #expect(card.model.artwork == nil)
}

@Test func iTunesArtworkUpgradesResolutionAndSelectsBestMatch() async throws {
    let upgraded = ITunesArtwork.upgradedArtworkURL(
        from: "https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/aa/bb/cover.jpg/100x100bb.jpg"
    )
    #expect(
        upgraded?.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/aa/bb/cover.jpg/600x600bb.jpg"
    )
    #expect(ITunesArtwork.upgradedArtworkURL(from: "https://evil.example.com/100x100bb.jpg") == nil)
    #expect(ITunesArtwork.upgradedArtworkURL(from: "http://is1-ssl.mzstatic.com/100x100bb.jpg") == nil)

    #expect(
        ITunesArtwork.storefronts(for: TrackInfo(title: "夜曲", artist: "周杰伦", album: "", duration: 226)) == ["cn", nil])
    #expect(
        ITunesArtwork.storefronts(for: TrackInfo(title: "Lemon", artist: "米津玄師", album: "", duration: 255)) == [
            "cn", nil,
        ])
    #expect(
        ITunesArtwork.storefronts(for: TrackInfo(title: "うっせぇわ", artist: "Ado", album: "", duration: 206)) == [
            "jp", nil,
        ])
    #expect(
        ITunesArtwork.storefronts(for: TrackInfo(title: "Folded", artist: "Kehlani", album: "Kehlani", duration: 210))
            == [nil, "cn"])

    let track = TrackInfo(title: "Folded", artist: "Kehlani", album: "Kehlani", duration: 210)
    let items: [ITunesArtwork.SearchItem] = [
        .init(
            trackName: "Folded (Live)",
            artistName: "Kehlani",
            collectionName: "Live Session",
            trackTimeMillis: 212_000,
            artworkUrl100: "https://is1-ssl.mzstatic.com/image/live/100x100bb.jpg",
            artworkUrl60: nil
        ),
        .init(
            trackName: "Folded",
            artistName: "Kehlani",
            collectionName: "Kehlani",
            trackTimeMillis: 211_000,
            artworkUrl100: "https://is1-ssl.mzstatic.com/image/studio/100x100bb.jpg",
            artworkUrl60: nil
        ),
    ]
    let picked = ITunesArtwork.bestArtworkURL(for: track, from: items)
    #expect(picked?.absoluteString == "https://is1-ssl.mzstatic.com/image/studio/600x600bb.jpg")

    // Falls back to relaxed duration matching when single vs album cut differs by >10s,
    // while still rejecting unrelated artists.
    let relaxedItems: [ITunesArtwork.SearchItem] = [
        .init(
            trackName: "Folded",
            artistName: "Wrong Artist",
            collectionName: "Other",
            trackTimeMillis: 210_000,
            artworkUrl100: "https://is1-ssl.mzstatic.com/image/wrong/100x100bb.jpg",
            artworkUrl60: nil
        ),
        .init(
            trackName: "Folded",
            artistName: "Kehlani",
            collectionName: "Folded - Single",
            trackTimeMillis: 228_000,
            artworkUrl100: "https://is1-ssl.mzstatic.com/image/single/100x100bb.jpg",
            artworkUrl60: nil
        ),
    ]
    let relaxedPicked = ITunesArtwork.bestArtworkURL(for: track, from: relaxedItems)
    #expect(relaxedPicked?.absoluteString == "https://is1-ssl.mzstatic.com/image/single/600x600bb.jpg")

    // End-to-end lookup decodes JSON payload without network access.
    let payload = Data(
        """
        {"resultCount":1,"results":[{"trackName":"Folded","artistName":"Kehlani","collectionName":"Kehlani","trackTimeMillis":210000,"artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/a/100x100bb.jpg"}]}
        """.utf8
    )
    let resolved = await ITunesArtwork.lookup(for: track) { _ in payload }
    #expect(resolved?.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/a/600x600bb.jpg")
}

@Test @MainActor func miniCardFallsBackToRemoteArtworkWhenAppleMusicReturnsNil() async throws {
    actor Calls {
        var lookups = 0
        var downloads = 0
        func recordLookup() { lookups += 1 }
        func recordDownload() { downloads += 1 }
    }
    let calls = Calls()
    let spy = SpyPlayerSource()
    spy.artwork = nil
    let png = try makeSolidPNG(r: 180, g: 100, b: 60)
    let loader = ArtworkLoader(maxEntries: 4) { _ in
        await calls.recordDownload()
        return png
    }
    let fallbackURL = try #require(URL(string: "https://is1-ssl.mzstatic.com/image/thumb/cover/600x600bb.jpg"))
    let card = MiniCardPresenter(
        source: spy,
        loader: loader,
        allowRemote: false,
        remoteLookup: { _ in
            await calls.recordLookup()
            return fallbackURL
        }
    )
    card.model.isVisible = true
    let track = TrackInfo(title: "Folded", artist: "Kehlani", album: "Kehlani", duration: 210)
    let state = PlaybackState(status: .playing, track: track, player: .music)

    // Offline mode: Apple Music returns nil, remote fallback must NOT run.
    card.update(state, timeline: .init(), style: .init(), status: "ok")
    for _ in 0..<50 where card.model.artworkTrackKey == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(card.model.artwork == nil)
    #expect(await calls.lookups == 0)
    #expect(await calls.downloads == 0)

    // Enabling remote access retries and populates artwork via fallback.
    card.setRemoteAccess(true)
    for _ in 0..<50 where card.model.artwork == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(card.model.artwork != nil)
    #expect(await calls.lookups == 1)
    #expect(await calls.downloads == 1)

    // When local Apple Music artwork IS present, remote fallback is never called.
    let localTrack = TrackInfo(title: "Local", artist: "Artist", album: "Album", duration: 180)
    spy.artwork = .data(png)
    card.update(
        PlaybackState(status: .playing, track: localTrack, player: .music), timeline: .init(), style: .init(),
        status: "ok")
    for _ in 0..<50 where card.model.artworkTrackKey != localTrack.cacheKey {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(card.model.artwork != nil)
    #expect(await calls.lookups == 1)
    #expect(await calls.downloads == 1)
}
