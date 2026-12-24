import Foundation
import Testing

@testable import Lyra

@Test func matchCleaningBilingualAndLanguageVersions() {
    // Strips bilingual parenthetical subtitles & multi-script artist tags (real QQ Music Ego case)
    let ego = TrackInfo(title: "Ego", artist: "BIGBANG", album: "Still Alive", duration: 205)
    #expect(
        TrackMatch.metadataScore(
            track: ego,
            candidateTitle: "Ego (自尊)",
            candidateArtists: ["BIGBANG (빅뱅)"],
            candidateAlbum: "Special Edition : Still Alive",
            candidateDuration: 205
        ) != nil
    )
    // Rejects explicit Japanese edition when playing the Korean original
    #expect(
        TrackMatch.metadataScore(
            track: ego,
            candidateTitle: "EGO (Japanese Version)",
            candidateArtists: ["BIGBANG (빅뱅)"],
            candidateAlbum: "ALIVE (Japanese Version)",
            candidateDuration: 205
        ) == nil
    )

    // Handles feat / Remastered decorations and multi-artist credits
    let pop = TrackInfo(
        title: "Blinding Lights (Remastered 2021)", artist: "The Weeknd, Guest", album: "After Hours", duration: 200)
    #expect(
        TrackMatch.metadataScore(
            track: pop,
            candidateTitle: "Blinding Lights",
            candidateArtists: ["The Weeknd"],
            candidateAlbum: "After Hours (Deluxe)",
            candidateDuration: 206
        ) != nil
    )

    // Traditional <-> Simplified equivalence for Chinese titles while preserving Japanese Kana titles
    let trad = TrackInfo(title: "愛在西元前", artist: "周杰倫", album: "范特西", duration: 234)
    #expect(
        TrackMatch.metadataScore(
            track: trad,
            candidateTitle: "爱在西元前",
            candidateArtists: ["周杰伦 (Jay Chou)"],
            candidateAlbum: "范特西",
            candidateDuration: 234
        ) != nil
    )
    let jp = TrackInfo(title: "夜に駆ける", artist: "YOASOBI", album: "THE BOOK", duration: 261)
    let jpVariants = TrackMatch.queryVariants(for: jp, chineseCatalog: true)
    #expect(jpVariants.first?.title == "夜に駆ける")
}

@Test func rankingPrioritizesWordSyncForeignTranslationAndConsensus() {
    let track = TrackInfo(title: "Ego", artist: "BIGBANG", album: "Still Alive", duration: 205)

    // Fake all-zero timestamp lyrics rejected
    let fakeLines = [
        Line(start: 0, end: 1, words: [Word(start: 0, end: 1, text: "Line 1")]),
        Line(start: 0, end: 1, words: [Word(start: 0, end: 1, text: "Line 2")]),
        Line(start: 0, end: 1, words: [Word(start: 0, end: 1, text: "Line 3")]),
        Line(start: 0, end: 1, words: [Word(start: 0, end: 1, text: "Line 4")]),
    ]
    #expect(!LyricRanking.isValidSynced(fakeLines))
    #expect(LyricRanking.isTranslationNotice("TME享有本翻译作品的著作权"))

    let jpWrongLines = LRCParser.parse(
        """
        [00:10]他の子とは違う君は アッ
        [00:20]何を着てもオシャレだな
        [00:40]近づけない儘オレは
        [02:50]君に落ちて行くだけさ
        """,
        duration: 205
    )
    let koLineOnly = LRCParser.parse(
        """
        [00:10]다른 여자와 달라 넌
        [00:20]뭘 입어도 멋이 나잖아
        [00:40]다가갈 수조차 없어 난
        [02:50]너에게 빠져버린 거야
        """,
        duration: 205
    )
    let koWordNoTrans = [
        Line(
            start: 10, end: 15,
            words: [Word(start: 10, end: 12, text: "다른 "), Word(start: 12, end: 15, text: "여자와 달라 넌")]),
        Line(
            start: 20, end: 25,
            words: [Word(start: 20, end: 22, text: "뭘 "), Word(start: 22, end: 25, text: "입어도 멋이 나잖아")]),
        Line(
            start: 40, end: 45,
            words: [Word(start: 40, end: 42, text: "다가갈 "), Word(start: 42, end: 45, text: "수조차 없어 난")]),
        Line(
            start: 170, end: 175,
            words: [Word(start: 170, end: 172, text: "너에게 "), Word(start: 172, end: 175, text: "빠져버린 거야")]),
    ]
    var koLineWithTrans = koLineOnly
    koLineWithTrans[0].translation = "你和别的女孩不一样"
    koLineWithTrans[1].translation = "无论穿什么都很帅气"
    koLineWithTrans[2].translation = "我甚至无法靠近你"
    koLineWithTrans[3].translation = "我已经深深陷入你"

    let candidates = [
        LyricCandidate(
            lyrics: Lyrics(lines: jpWrongLines, source: "网易云音乐", fetchedAt: Date()),
            matchedTitle: "Ego", matchedArtist: "BIGBANG", matchedAlbum: "ALIVE", reportedDuration: 205,
            providerOrder: 0
        ),
        LyricCandidate(
            lyrics: Lyrics(lines: koLineOnly, source: "LRCLIB", fetchedAt: Date()),
            matchedTitle: "Ego", matchedArtist: "BIGBANG", matchedAlbum: "Still Alive", reportedDuration: 205,
            providerOrder: 1
        ),
        LyricCandidate(
            lyrics: Lyrics(lines: koLineWithTrans, source: "QQ 音乐", fetchedAt: Date()),
            matchedTitle: "Ego (自尊)", matchedArtist: "BIGBANG", matchedAlbum: "Special Edition : Still Alive",
            reportedDuration: 205, providerOrder: 2
        ),
        LyricCandidate(
            lyrics: Lyrics(lines: koWordNoTrans, source: "酷狗音乐", fetchedAt: Date()),
            matchedTitle: "Ego", matchedArtist: "BIGBANG", matchedAlbum: "Special Edition : Still Alive",
            reportedDuration: 205, providerOrder: 3
        ),
    ]

    let ranked = LyricRanking.rank(candidates, for: track)
    // Word-synced Korean Kugou beats line-synced & wrong Japanese version
    #expect(ranked.first?.lyrics.source == "酷狗音乐")
    // Among line-synced Korean peers, translated QQ beats untranslated LRCLIB, and Japanese outlier ranks last
    let sources = ranked.map(\.lyrics.source)
    #expect(sources.firstIndex(of: "QQ 音乐")! < sources.firstIndex(of: "LRCLIB")!)
    #expect(sources.last == "网易云音乐")

    // Cross-source translation borrowing grafts QQ's Chinese translation onto Kugou's word-synced winner
    let borrowed = LyricRanking.borrowTranslation(into: ranked[0], from: Array(ranked.dropFirst()))
    #expect(borrowed.lyrics.isWordSynced)
    #expect(borrowed.lyrics.hasTranslation)
    #expect(borrowed.lyrics.lines[0].translation == "你和别的女孩不一样")
    #expect(borrowed.lyrics.lines[3].translation == "我已经深深陷入你")
    #expect(borrowed.lyrics.translationSource == "QQ 音乐")
}

@Test func decodersKRCQRCAndKuwoLRCX() throws {
    // 1. Kugou KRC XOR + zlib + embedded Chinese translation track
    let langJSON = #"{"content":[{"type":1,"lyricContent":[["你好世界"],["再见"]]}]}"#
    let langB64 = Data(langJSON.utf8).base64EncodedString()
    let krcPlain =
        "[language:\(langB64)]\n[1000,2000]<0,800,0>Hello <800,1200,0>world\n[4000,1500]<0,700,0>Bye<700,800,0>!"
    let compressed = try #require(LyricZlib.compress(Data(krcPlain.utf8)))
    let xorKey: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47, 0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69,
    ]
    var krcBytes = Data("krc1".utf8)
    for (i, b) in compressed.enumerated() { krcBytes.append(b ^ xorKey[i % xorKey.count]) }

    let decryptedKRC = try #require(KugouKRC.decryptBytes(krcBytes))
    let krcLines = KugouKRC.parse(decryptedKRC)
    #expect(krcLines.count == 2)
    #expect(krcLines[0].text == "Hello world")
    #expect(krcLines[0].words.count == 2)
    #expect(abs(krcLines[0].words[1].start - 1.8) < 0.001)
    #expect(krcLines[0].translation == "你好世界")
    #expect(krcLines[1].translation == "再见")

    // 2. QQ QRC custom 3DES + zlib + unescaped quote extraction
    let qrcXML =
        #"<QrcInfos><LyricInfo><Lyric_1 LyricType="1" LyricContent="[1000,2000]Say (1000,500)&quot;hi&quot;(1500,500) (2000,300)now(2300,700)"/></LyricInfo></QrcInfos>"#
    var qrcZlib = try #require(LyricZlib.compress(Data(qrcXML.utf8)))
    while qrcZlib.count % 8 != 0 { qrcZlib.append(0) }
    let encryptedQRC = try #require(QQCustom3DES.encrypt(qrcZlib))
    let hexQRC = encryptedQRC.map { String(format: "%02x", $0) }.joined()

    let decryptedQRC = try #require(QQQRC.decryptHex(hexQRC))
    let extractedQRC = try #require(QQQRC.extractContent(decryptedQRC))
    let qrcLines = QQQRC.parse(extractedQRC)
    #expect(qrcLines.count == 1)
    #expect(qrcLines[0].text == #"Say "hi" now"#)
    #expect(qrcLines[0].words.count == 3)
    #expect(abs(qrcLines[0].words[2].start - 2.3) < 0.001)

    // 3. Kuwo LRCX decode & baked web translations
    // [kuwo:071] -> octal 071 = 57 -> k1 = 5, k2 = 7
    // For relStart=200ms, relDur=400ms: a+b = 2*5*200 = 2000, a-b = 2*7*400 = 5600 -> a = 3800, b = -1800
    let lrcxPlain = "[kuwo:071]\n[00:10.000]<3800,-1800>Hi <5000,-5000>there\n[00:15.000]<0,0>嗨这里\n"
    var xored = Data(lrcxPlain.utf8)
    let key = Array("yeelion".utf8)
    for i in xored.indices { xored[i] ^= key[i % key.count] }
    let lrcxZlib = try #require(LyricZlib.compress(Data(xored.base64EncodedString().utf8)))
    var rawLRCX = Data("TP=content\r\nlrcx=1\r\n\r\n".utf8)
    rawLRCX.append(lrcxZlib)

    let decodedLRCX = try #require(KuwoLRCX.decode(rawLRCX))
    let lrcxLines = KuwoLRCX.parse(decodedLRCX, duration: 30)
    #expect(lrcxLines.count == 1)
    #expect(lrcxLines[0].text == "Hi there")
    #expect(abs(lrcxLines[0].words[0].start - 10.2) < 0.001)

    let baked = LyricMerge.extractKuwoBakedTranslations(
        from: [
            (10.0, "Hello world"),
            (15.0, "你好世界"), (15.0, "Second line"),
            (20.0, "第二句"), (20.0, "Third line"),
            (25.0, "第三句"), (25.0, "Fourth line"),
            (30.0, "第四句"),
        ],
        duration: 35
    )
    #expect(baked.count == 4)
    #expect(baked[0].text == "Hello world" && baked[0].translation == "你好世界")
    #expect(baked[3].text == "Fourth line" && baked[3].translation == "第四句")
}

@Test func petitWSYAndVibeBuilders() {
    let wsy = """
        <wsy><line><word><starttime>1000</starttime><endtime>1100</endtime><wordstring>H</wordstring></word>
        <word><starttime>1100</starttime><endtime>1300</endtime><wordstring>i</wordstring></word>
        <word><starttime>1300</starttime><endtime>1400</endtime><wordstring> </wordstring></word>
        <word><starttime>1400</starttime><endtime>2000</endtime><wordstring>世界</wordstring></word></line></wsy>
        """
    let lines = PetitLyrics.parseWSYBase64(Data(wsy.utf8).base64EncodedString(), duration: 10)
    #expect(lines.count == 1)
    #expect(lines[0].text == "Hi 世界")
    #expect(lines[0].words.count == 2)
    #expect(lines[0].words[0].text == "Hi ")

    let vibeLines = Vibe().buildLines(starts: [1.0, 5.0], texts: ["첫 줄", "둘째 줄"], duration: 12)
    #expect(vibeLines.map(\.text) == ["첫 줄", "둘째 줄"])
    #expect(vibeLines[0].end == 5.0)
}

private struct MockCandidateProvider: LyricsProvider {
    let name: String
    let candidates: [LyricCandidate]
    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        Array(candidates.prefix(limit))
    }
}

@Test func concurrentStoreRanksAndBorrowsTranslations() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }

    let track = TrackInfo(title: "Beat It", artist: "Michael Jackson", album: "Thriller", duration: 258)
    let wordOnly = [
        Line(
            start: 10, end: 14,
            words: [Word(start: 10, end: 12, text: "They told him "), Word(start: 12, end: 14, text: "don't you ever")]),
        Line(
            start: 20, end: 24,
            words: [Word(start: 20, end: 22, text: "Come around "), Word(start: 22, end: 24, text: "here")]),
        Line(
            start: 30, end: 34,
            words: [Word(start: 30, end: 32, text: "Don't wanna "), Word(start: 32, end: 34, text: "see your face")]),
        Line(
            start: 200, end: 205,
            words: [Word(start: 200, end: 202, text: "Just "), Word(start: 202, end: 205, text: "beat it")]),
    ]
    let lineWithTrans = [
        Line(
            start: 10, end: 14, words: [Word(start: 10, end: 14, text: "They told him don't you ever")],
            translation: "他们告诉他别再来"),
        Line(start: 20, end: 24, words: [Word(start: 20, end: 24, text: "Come around here")], translation: "别在这附近晃悠"),
        Line(
            start: 30, end: 34, words: [Word(start: 30, end: 34, text: "Don't wanna see your face")],
            translation: "不想看见你的脸"),
        Line(start: 200, end: 205, words: [Word(start: 200, end: 205, text: "Just beat it")], translation: "快滚吧"),
    ]

    let p1 = MockCandidateProvider(
        name: "网易云音乐",
        candidates: [
            LyricCandidate(
                lyrics: Lyrics(lines: lineWithTrans, source: "网易云音乐", fetchedAt: Date()),
                matchedTitle: "Beat It", matchedArtist: "Michael Jackson", matchedAlbum: "Thriller",
                reportedDuration: 258
            )
        ]
    )
    let p2 = MockCandidateProvider(
        name: "AMLL",
        candidates: [
            LyricCandidate(
                lyrics: Lyrics(lines: wordOnly, source: "AMLL", fetchedAt: Date()),
                matchedTitle: "Beat It", matchedArtist: "Michael Jackson", matchedAlbum: "Thriller",
                reportedDuration: 258
            )
        ]
    )

    // Even when line-synced provider is listed first, concurrent ranking picks word-synced AMLL + borrows NetEase translation!
    let store = LyricsStore(providers: [p1, p2], directory: dir)
    let chosen = try #require(try await store.lyrics(for: track, forceRefresh: true))
    #expect(chosen.isWordSynced)
    #expect(chosen.hasTranslation)
    #expect(chosen.origin == LyricOrigin(primary: "AMLL", translation: "网易云音乐"))
    #expect(chosen.lines[0].translation == "他们告诉他别再来")

    let manualChoices = try await store.search(track)
    #expect(manualChoices.first?.origin == chosen.origin)
    #expect(manualChoices.count == 3)
}

@Test func librarySourceRecommendedOrder() {
    #expect(
        LibrarySource.recommendedOrder == [
            .appleMusic, .amll, .kugou, .netease, .qq, .kuwo, .lrclib, .vibe, .petitlyrics,
        ]
    )
    #expect(LibrarySource.allCases.count == 9)
    #expect(!LibrarySource.appleMusic.defaultEnabled)
    for source in LibrarySource.allCases where source != .appleMusic {
        #expect(source.defaultEnabled)
    }
}

private actor CountingFailProvider: LyricsProvider {
    nonisolated let name = "FlakySource"
    private(set) var calls = 0
    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        calls += 1
        throw URLError(.timedOut)
    }
}

@Test func circuitBreakerAndSecurityGuardsAndCacheLRU() async throws {
    // 1. Security guards: AMLL path traversal & PetitLyrics XML DOCTYPE/ENTITY rejection
    #expect(AMLL.isSafeRawFileName("1689087424000-39523898-47876155.ttml"))
    #expect(!AMLL.isSafeRawFileName("../secret.ttml"))
    #expect(!AMLL.isSafeRawFileName("sub/file.ttml"))
    #expect(!AMLL.isSafeRawFileName("plain.txt"))

    #expect(PetitLyrics.isSafeXML(Data("<response><status>00000000</status></response>".utf8)))
    #expect(!PetitLyrics.isSafeXML(Data("<!DOCTYPE foo [<!ENTITY x \"a\">]><response/>".utf8)))
    #expect(!PetitLyrics.isSafeXML(Data("<!ENTITY x \"a\"><response/>".utf8)))

    // 2. Circuit breaker skips flaky source in automatic mode after 3 failures, but manual search still probes it
    let breaker = SourceCircuitBreaker(failureThreshold: 3, cooldown: 300)
    let flaky = CountingFailProvider()
    let healthyLines = LRCParser.parse("[00:01]Line 1\n[00:05]Line 2\n[00:10]Line 3\n[00:15]Line 4", duration: 20)
    let healthy = MockCandidateProvider(
        name: "Healthy",
        candidates: [
            LyricCandidate(
                lyrics: Lyrics(lines: healthyLines, source: "Healthy", fetchedAt: Date()),
                matchedTitle: "Song", matchedArtist: "Artist", matchedAlbum: "Album", reportedDuration: 20
            )
        ]
    )
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LyricsStore(providers: [flaky, healthy], directory: dir, maxAutomaticCacheEntries: 2, breaker: breaker)
    let track = TrackInfo(title: "Song", artist: "Artist", album: "Album", duration: 20)

    for _ in 0..<3 {
        _ = try await store.sources.collectRanked(for: track, perProviderLimit: 1, useCircuitBreaker: true)
    }
    #expect(await flaky.calls == 3)
    #expect(await breaker.isOpen(for: "FlakySource"))

    // 4th automatic call skips the cooled-down flaky source
    _ = try await store.sources.collectRanked(for: track, perProviderLimit: 1, useCircuitBreaker: true)
    #expect(await flaky.calls == 3)

    // Manual search bypasses breaker and probes all enabled sources
    _ = try await store.search(track)
    #expect(await flaky.calls == 4)

    // 3. Automatic cache LRU pruning keeps newest entries and never deletes pinned .local.json
    let t1 = TrackInfo(title: "One", artist: "A", album: "X", duration: 20)
    let t2 = TrackInfo(title: "Two", artist: "A", album: "X", duration: 20)
    let t3 = TrackInfo(title: "Three", artist: "A", album: "X", duration: 20)
    let pinnedLyrics = Lyrics(lines: healthyLines, source: "本地", fetchedAt: Date())
    try await store.lock(pinnedLyrics, for: t1)
    _ = try await store.lyrics(for: t1, forceRefresh: true)
    try await Task.sleep(nanoseconds: 20_000_000)
    _ = try await store.lyrics(for: t2, forceRefresh: true)
    try await Task.sleep(nanoseconds: 20_000_000)
    _ = try await store.lyrics(for: t3, forceRefresh: true)

    #expect(try await store.summary().count == 2)
    let lockedStillThere = try await store.lyrics(for: t1, forceRefresh: false, pinned: true)
    #expect(lockedStillThere?.source == "本地")
}

private actor ModeRecordingProvider: LyricsProvider {
    nonisolated let name: String
    private let strictLines: [Line]?
    private let relaxedLines: [Line]?
    private let failAlways: Bool
    private(set) var recordedModes: [Bool] = []

    init(name: String, strictLines: [Line]? = nil, relaxedLines: [Line]? = nil, failAlways: Bool = false) {
        self.name = name
        self.strictLines = strictLines
        self.relaxedLines = relaxedLines
        self.failAlways = failAlways
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        let isRelaxed = TrackMatch.relaxedSearch
        recordedModes.append(isRelaxed)
        if failAlways { throw URLError(.notConnectedToInternet) }
        let lines = isRelaxed ? relaxedLines : strictLines
        guard let lines else { return [] }
        return [
            LyricCandidate(
                lyrics: Lyrics(lines: lines, source: name, fetchedAt: Date()),
                matchedTitle: "Disease",
                matchedArtist: "Lady Gaga",
                matchedAlbum: "MAYHEM",
                reportedDuration: 230
            )
        ]
    }
}

@Test func baseTitleAndRelaxedMatchingAllowExclusiveLiveAlternatives() {
    #expect(TrackMatch.baseTitle("Disease (Apple Music Live)") == "Disease")
    #expect(TrackMatch.baseTitle("Disease (The Antidote Live)") == "Disease")
    #expect(TrackMatch.baseTitle("Disease - Live at Coachella") == "Disease")
    #expect(TrackMatch.baseTitle("(What's the Story) Morning Glory?") == "(What's the Story) Morning Glory?")

    let liveTrack = TrackInfo(
        title: "Disease (Apple Music Live)",
        artist: "Lady Gaga",
        album: "Apple Music Live: MAYHEM Requiem",
        duration: 231
    )

    // Strict matching must keep rejecting studio and distinct live editions.
    #expect(
        TrackMatch.metadataScore(
            track: liveTrack,
            candidateTitle: "Disease",
            candidateArtists: ["Lady Gaga"],
            candidateAlbum: "MAYHEM",
            candidateDuration: 230
        ) == nil
    )
    #expect(
        TrackMatch.metadataScore(
            track: liveTrack,
            candidateTitle: "Disease (The Antidote Live)",
            candidateArtists: ["Lady Gaga"],
            candidateAlbum: "Disease (The Antidote Live)",
            candidateDuration: 274
        ) == nil
    )

    // Relaxed matching generates a base-title query and admits both alternatives while ranking closer duration higher.
    let relaxedVariants = TrackMatch.queryVariants(for: liveTrack, chineseCatalog: false, relaxed: true)
    #expect(relaxedVariants.contains { $0.title == "Disease" && $0.artist == "Lady Gaga" })

    let studioScore = TrackMatch.metadataScore(
        track: liveTrack,
        candidateTitle: "Disease",
        candidateArtists: ["Lady Gaga"],
        candidateAlbum: "MAYHEM",
        candidateDuration: 230,
        relaxed: true
    )
    let altLiveScore = TrackMatch.metadataScore(
        track: liveTrack,
        candidateTitle: "Disease (The Antidote Live)",
        candidateArtists: ["Lady Gaga"],
        candidateAlbum: "Disease (The Antidote Live)",
        candidateDuration: 274,
        relaxed: true
    )
    #expect(studioScore != nil)
    #expect(altLiveScore != nil)
    #expect(studioScore! > altLiveScore!)

    // Unrelated songs and wrong artists remain rejected even in relaxed mode.
    #expect(
        TrackMatch.metadataScore(
            track: liveTrack,
            candidateTitle: "Poker Face",
            candidateArtists: ["Lady Gaga"],
            candidateAlbum: "The Fame",
            candidateDuration: 237,
            relaxed: true
        ) == nil
    )
    #expect(
        TrackMatch.metadataScore(
            track: liveTrack,
            candidateTitle: "DISEASE",
            candidateArtists: ["鹤The Crane"],
            candidateAlbum: "DISEASE",
            candidateDuration: 262,
            relaxed: true
        ) == nil
    )
}

@Test func storeSearchFallsBackToRelaxedOnlyWhenStrictSucceedsEmpty() async throws {
    let sampleLines = LRCParser.parse("[00:10]Line 1\n[00:20]Line 2\n[00:30]Line 3\n[00:40]Line 4", duration: 230)
    let track = TrackInfo(
        title: "Disease (Apple Music Live)",
        artist: "Lady Gaga",
        album: "Apple Music Live: MAYHEM Requiem",
        duration: 231
    )

    // 1. Strict returns empty -> automatically retries in relaxed mode and returns candidate.
    let fallbackProvider = ModeRecordingProvider(name: "Fallback", strictLines: nil, relaxedLines: sampleLines)
    let dir1 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir1) }
    let store1 = LyricsStore(providers: [fallbackProvider], directory: dir1)
    let found = try await store1.search(track)
    #expect(found.count == 1)
    #expect(await fallbackProvider.recordedModes == [false, true])

    // 2. Strict succeeds with results -> does not trigger relaxed fallback.
    let strictProvider = ModeRecordingProvider(name: "StrictHit", strictLines: sampleLines, relaxedLines: sampleLines)
    let dir2 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir2) }
    let store2 = LyricsStore(providers: [strictProvider], directory: dir2)
    let strictFound = try await store2.search(track)
    #expect(strictFound.count == 1)
    #expect(await strictProvider.recordedModes == [false])

    // 3. All providers fail with network error -> throws without retrying relaxed mode.
    let failingProvider = ModeRecordingProvider(name: "Offline", failAlways: true)
    let dir3 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir3) }
    let store3 = LyricsStore(providers: [failingProvider], directory: dir3)
    await #expect(throws: Error.self) { try await store3.search(track) }
    #expect(await failingProvider.recordedModes == [false])
}

@Test @MainActor func lyricSearchHelpersClearAlbumOnEditAndFormatVersionDetail() {
    let track = TrackInfo(
        title: "Disease (Apple Music Live)",
        artist: "Lady Gaga",
        album: "Apple Music Live: MAYHEM Requiem",
        duration: 231,
        spotifyID: "1234567890123456789012"
    )

    let unchanged = LyricSearch.queryTrack(from: track, title: track.title, artist: track.artist)
    #expect(!unchanged.edited)
    #expect(unchanged.song.album == track.album)
    #expect(unchanged.song.spotifyID == track.spotifyID)

    let edited = LyricSearch.queryTrack(from: track, title: "  Disease  ", artist: "Lady Gaga")
    #expect(edited.edited)
    #expect(edited.song.title == "Disease")
    #expect(edited.song.album.isEmpty)
    #expect(edited.song.spotifyID == nil)
    #expect(edited.song.duration == 231)

    let lines = LRCParser.parse("[00:10]Line 1", duration: 230)
    let studio = Lyrics(
        lines: lines, source: "LRCLIB", fetchedAt: Date(), matchedTitle: "Disease", matchedAlbum: "MAYHEM")
    #expect(LyricSearch.versionDetail(for: studio, trackTitle: track.title) == "Disease · MAYHEM")

    let sameAlbumTitle = Lyrics(
        lines: lines, source: "QQ 音乐", fetchedAt: Date(), matchedTitle: "Disease (The Antidote Live)",
        matchedAlbum: "Disease (The Antidote Live)")
    #expect(
        LyricSearch.versionDetail(for: sameAlbumTitle, trackTitle: track.title) == "Disease (The Antidote Live)")

    let sameTitle = Lyrics(
        lines: lines, source: "AMLL", fetchedAt: Date(), matchedTitle: "Disease (Apple Music Live)",
        matchedAlbum: "Apple Music Live: MAYHEM Requiem")
    #expect(LyricSearch.versionDetail(for: sameTitle, trackTitle: track.title) == "Apple Music Live: MAYHEM Requiem")
}

@Test func amllRelaxedSearchMatchesBaseTitleAndIgnoresDurationCap() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let indexURL = dir.appendingPathComponent("amll-raw-index.jsonl")
    let indexLine =
        #"{"rawLyricFile":"disease-studio.ttml","metadata":[["musicName",["Disease"]],["artists",["Lady Gaga"]],["album",["MAYHEM"]]]}"#
    try Data((indexLine + "\n").utf8).write(to: indexURL)

    let ttml = """
        <tt><body>
        <p begin="10s" end="14s">There are no more tears to cry</p>
        <p begin="20s" end="24s">I heard you beggin' for life</p>
        <p begin="30s" end="34s">Runnin' out of medicine</p>
        <p begin="260s" end="265s">Outro past live track duration</p>
        </body></tt>
        """
    let provider = AMLL(indexFile: indexURL) { url in
        if url.path.contains("/raw-lyrics/disease-studio.ttml") {
            return Data(ttml.utf8)
        }
        return nil
    }
    let liveTrack = TrackInfo(
        title: "Disease (Apple Music Live)",
        artist: "Lady Gaga",
        album: "Apple Music Live: MAYHEM Requiem",
        duration: 231
    )

    let strictResults = try await provider.search(liveTrack, limit: 2)
    #expect(strictResults.isEmpty)

    let relaxedResults = try await TrackMatch.$relaxedSearch.withValue(true) {
        try await provider.search(liveTrack, limit: 2)
    }
    #expect(relaxedResults.count == 1)
    #expect(relaxedResults.first?.matchedTitle == "Disease")
    #expect(relaxedResults.first?.matchedAlbum == "MAYHEM")
}
