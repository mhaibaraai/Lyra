import AppKit
import Foundation
import Testing

@testable import Lyra

@Test func presentationModes() {
    var style = DesktopStyle()
    let lines = LRCParser.parse("[00:00]風\n[00:00]Wind\n[00:02]夜", duration: 5)
    #expect(style.secondary(lines[0], lines[1]) == "Wind")
    style.rows = .next
    #expect(style.secondary(lines[0], lines[1]) == "夜")
    style.rows = .single
    #expect(style.secondary(lines[0], lines[1]) == nil)
    style.script = .simplified
    #expect(style.convert("風") == "风")
    style.script = .traditional
    #expect(style.convert("风") == "風")
    #expect(style.hidden(fullScreen: false, capturing: true))
    style.hideOnCapture = false
    #expect(!style.hidden(fullScreen: false, capturing: true))
    #expect(style.hidden(fullScreen: true, capturing: false))
    style.hideFullScreen = false
    #expect(!style.hidden(fullScreen: true, capturing: false))
}

@Test func recommendedDefaultsAndPalettes() throws {
    var style = DesktopStyle()
    #expect(style.script == .simplified)
    #expect(style.backdrop == .darkGlass)
    #expect(style.textShadow == .soft)
    #expect(style.size == 18)
    #expect(style.spacing == 0)
    #expect(style.lineSpacing == 0)
    #expect(abs(style.maxSpanRatio - 0.72) < 0.001)
    #expect(style.opacity == 1.0)
    #expect(style.hideFullScreen)
    #expect(style.hideOnCapture)
    #expect(style.showMenuBarIcon)
    #expect(style.hoverAction == .controls)
    #expect(style.announce)
    #expect(!style.fadeOnHover)
    #expect(style.isDefaultAppearance)
    #expect(style.isDefaultGeneral)
    #expect(style.matchedPaletteID == "frost-white")
    #expect(LyricPalette.all.count == 6)
    #expect(LyricPalette.all.allSatisfy { !$0.name.localizedCaseInsensitiveContains("nuxt") })

    style.hoverAction = .fade
    #expect(!style.isDefaultGeneral)
    style.showMenuBarIcon = false
    #expect(style.hoverAction == .controls)
    #expect(!style.shouldFade(near: true))
    style.hoverAction = .fade
    #expect(style.hoverAction == .controls)
    style.hoverAction = .none
    #expect(style.hoverAction == .controls)

    style.size = 42
    style.spacing = 16
    style.maxSpanRatio = 0.45
    style.backdrop = .none
    style.textShadow = .crisp
    #expect(!style.isDefaultAppearance)
    style.resetAppearance()
    #expect(style.isDefaultAppearance)
    #expect(style.backdrop == .darkGlass)
    #expect(style.textShadow == .soft)
    #expect(style.size == 18)
    #expect(style.spacing == 0)
    #expect(abs(style.maxSpanRatio - 0.72) < 0.001)
    // Resetting appearance preserves general behavior toggles.
    #expect(!style.showMenuBarIcon)
    #expect(style.hoverAction == .controls)

    style.resetGeneral()
    #expect(style.isDefaultGeneral)
    #expect(style.showMenuBarIcon)
    #expect(style.hoverAction == .controls)

    for palette in LyricPalette.all {
        style.apply(palette)
        #expect(style.matchedPaletteID == palette.id)
    }

    style.sung = Ink(hex: 0x123456)
    #expect(style.matchedPaletteID == nil)
    L10n.withLanguage(.zhHans) {
        #expect(style.matchedPaletteName == "自定义")
    }
    L10n.withLanguage(.en) {
        #expect(style.matchedPaletteName == "Custom")
    }

    let encoded = try JSONEncoder().encode(style)
    let decoded = try JSONDecoder().decode(DesktopStyle.self, from: encoded)
    #expect(decoded == style)

    // Verify legacy JSON with removed stroke/shadow/spacing/contrastPreference keys decodes cleanly.
    let legacyJSON = """
        {"rows":"自动","script":"原文","hoverPreference":false,"contrastPreference":true,"locked":true,"vertical":false,"hideFullScreen":false,"announce":false,"karaoke":true,"fontName":"","size":28,"weight":6,"spacing":8,"align":1,"opacity":0.95,"stroke":1,"shadow":4,"sung":{"red":1,"green":1,"blue":1,"alpha":1},"pending":{"red":1,"green":1,"blue":1,"alpha":0.5},"subtitle":{"red":1,"green":1,"blue":1,"alpha":0.8}}
        """
    let legacy = try JSONDecoder().decode(DesktopStyle.self, from: Data(legacyJSON.utf8))
    #expect(legacy.backdrop == .darkGlass)
    #expect(legacy.hoverAction == .none)
    #expect(legacy.hideOnCapture)
    #expect(legacy.showMenuBarIcon)
}

@Test func smartWrapEnglishAndPunctuation() {
    let measure: (String) -> CGFloat = { CGFloat($0.count) * 10 }

    let short = Line(start: 0, end: 4, words: [Word(start: 0, end: 4, text: "Making a scene")])
    let shortRows = LyricWrap.wrap(short, maxExtent: 450, measure: measure)
    #expect(shortRows.map(\.text) == ["Making a scene"])

    let clause = Line(
        start: 50, end: 56,
        words: [Word(start: 50, end: 56, text: "'Cause I see no other way around it, baby, you're mine tonight")])
    let clauseRows = LyricWrap.wrap(clause, maxExtent: 450, measure: measure)
    #expect(clauseRows.map(\.text) == ["'Cause I see no other way around it,", "baby, you're mine tonight"])

    let long = Line(
        start: 37, end: 42,
        words: [Word(start: 37, end: 42, text: "Don't you wait too long, come cool me down like one, two, three (ah)")])
    let longRows = LyricWrap.wrap(long, maxExtent: 450, measure: measure)
    #expect(longRows.count == 2)
    #expect(longRows.allSatisfy { measure($0.text) <= 450 })
    #expect(longRows.joinedTextIgnoringBreaks == long.text)
}

@Test func smartWrapCJKAndPunctuationRules() {
    let measure: (String) -> CGFloat = { CGFloat($0.count) * 20 }

    let punctuated = Line(
        start: 0, end: 5,
        words: [Word(start: 0, end: 5, text: "风吹过夏夜的晚风，带走了所有未曾说出口的温柔")])
    let punctuatedRows = LyricWrap.wrap(punctuated, maxExtent: 300, measure: measure)
    #expect(punctuatedRows.map(\.text) == ["风吹过夏夜的晚风，", "带走了所有未曾说出口的温柔"])

    let plain = Line(
        start: 0, end: 5,
        words: [Word(start: 0, end: 5, text: "我在无人的街头走过一个又一个寂寞的黄昏")])
    let plainRows = LyricWrap.wrap(plain, maxExtent: 260, measure: measure)
    #expect(plainRows.count == 2)
    #expect(abs(plainRows[0].text.count - plainRows[1].text.count) <= 1)

    let brackets = Line(
        start: 0, end: 5,
        words: [Word(start: 0, end: 5, text: "今夜的风吹过（夏天的海边）留下温柔回忆")])
    let bracketRows = LyricWrap.wrap(brackets, maxExtent: 240, measure: measure)
    #expect(bracketRows.count == 2)
    #expect(bracketRows[0].text.last != "（")
    #expect(bracketRows[1].text.first != "）")
}

@Test func smartWrapPreservesWordTimings() {
    let words = [
        Word(start: 0, end: 1, text: "Don't "),
        Word(start: 1, end: 2, text: "wait "),
        Word(start: 2, end: 3, text: "too "),
        Word(start: 3, end: 4, text: "long, "),
        Word(start: 4, end: 5, text: "come "),
        Word(start: 5, end: 6, text: "cool "),
        Word(start: 6, end: 7, text: "me "),
        Word(start: 7, end: 8, text: "down"),
    ]
    let line = Line(start: 0, end: 8, words: words)
    let rows = LyricWrap.wrap(line, maxExtent: 240) { CGFloat($0.count) * 10 }
    #expect(rows.map(\.text) == ["Don't wait too long,", "come cool me down"])
    for row in rows {
        #expect(row.words.map(\.text).joined() == row.text)
    }
    #expect(rows[0].words.last?.text == "long,")
    #expect(rows[0].words.last?.end == 4)
    #expect(rows[1].words.first?.text == "come ")
    #expect(rows[1].words.first?.start == 4)
}

@Test @MainActor func karaokeLayerWrapsLongLinesWithinLimit() {
    var style = DesktopStyle()
    style.size = 28
    let short = Line(start: 0, end: 3, words: [Word(start: 0, end: 3, text: "Hello world")])
    let long = Line(
        start: 0, end: 6,
        words: [
            Word(start: 0, end: 2, text: "Don't you wait too long, "),
            Word(start: 2, end: 4, text: "come cool me down "),
            Word(start: 4, end: 6, text: "like one, two, three (ah)"),
        ])
    let shortLayer = KaraokeLineLayer()
    shortLayer.configure(short, style: style, secondary: false, limit: 600, scale: 2, elapsed: 1)

    let longLayer = KaraokeLineLayer()
    longLayer.configure(long, style: style, secondary: false, limit: 600, scale: 2, elapsed: 3)
    #expect(longLayer.bounds.width <= 600)
    #expect(longLayer.bounds.height > shortLayer.bounds.height * 1.5)
    longLayer.preview(vertical: false)

    style.vertical = true
    let verticalLayer = KaraokeLineLayer()
    verticalLayer.configure(long, style: style, secondary: false, limit: 420, scale: 2, elapsed: 2)
    #expect(verticalLayer.usedRotatedVertical)
    #expect(verticalLayer.bounds.height <= 420)
    #expect(verticalLayer.bounds.width > shortLayer.bounds.height)
    verticalLayer.preview(vertical: true)

    let cjk = Line(start: 0, end: 4, words: [Word(start: 0, end: 4, text: "她叫我去她的房间")])
    let cjkVertical = KaraokeLineLayer()
    cjkVertical.configure(cjk, style: style, secondary: false, limit: 420, scale: 2, elapsed: 2)
    #expect(!cjkVertical.usedRotatedVertical)
    #expect(cjkVertical.bounds.height > cjkVertical.bounds.width)
}

@Test @MainActor func verticalMixedKoreanAndTranslationAlignAndNeverClip() {
    var style = DesktopStyle()
    style.vertical = true
    style.backdrop = .darkGlass
    style.size = 18
    style.align = 2

    let canvas = LyricCanvas(frame: CGRect(x: 0, y: 0, width: 160, height: 740), blendingMode: .withinWindow)
    let line = Line(
        start: 0,
        end: 6,
        words: [
            Word(start: 0, end: 2, text: "천천히 널 잠재울 "),
            Word(start: 2, end: 4, text: "FIRE "),
            Word(start: 4, end: 6, text: "잔인할 만큼 아름다운"),
        ],
        translation: "(ROSÉ) 慢慢将你催眠的火焰 美丽得如此残忍"
    )
    canvas.draw(line, next: nil, elapsed: 3, style: style)

    // Parallel vertical columns must top-align regardless of block alignment (top / center / bottom).
    #expect(abs(canvas.main.frame.maxY - canvas.subtitle.frame.maxY) <= 1.0)
    // Both columns must fit comfortably inside the dark capsule with full top and bottom padding.
    let backdrop = canvas.activeArea(for: style)
    #expect(canvas.main.frame.minY >= backdrop.minY + 14)
    #expect(canvas.subtitle.frame.minY >= backdrop.minY + 14)
    #expect(canvas.main.frame.maxY <= backdrop.maxY - 14)
    // Compact Korean word spaces + inline rotated Latin keep the 28-char line well below old bloated 546pt height.
    #expect(canvas.main.bounds.height < 460)

    // Verify VerticalTextLayout tokenizes spaces, inline rotated Latin, vertical punctuation, and monotonic Y offsets.
    let layout = VerticalTextLayout.build("천천히 FIRE「夜」", font: style.font(18))
    #expect(
        layout.atoms.contains {
            if case .rotatedInline("FIRE") = $0.kind { return true }
            return false
        })
    #expect(
        layout.atoms.contains {
            if case .upright("﹁") = $0.kind { return true }
            return false
        })
    #expect(
        layout.atoms.contains {
            if case .space = $0.kind { return true }
            return false
        })
    #expect(layout.yOffset(forCharIndex: 0) < layout.yOffset(forCharIndex: 4))
    #expect(layout.yOffset(forCharIndex: 4) < layout.yOffset(forCharIndex: 8))
    #expect(layout.yOffset(forCharIndex: layout.totalChars) == layout.size.height)
}

@Test @MainActor func verticalSpacingZeroHasNoForcedGapAndRespondsImmediately() {
    var style = DesktopStyle()
    style.vertical = true
    style.backdrop = .darkGlass
    style.size = 18
    style.spacing = 0

    let line = Line(
        start: 0, end: 5,
        words: [Word(start: 0, end: 5, text: "Maybe I'mma get a little anxious")],
        translation: "也许我会有些许忧虑"
    )

    // 1. Desktop tight-fit layout: spacing 0 must mean 0pt gap between main and subtitle frames.
    let tightCanvas = LyricCanvas(frame: .zero, blendingMode: .withinWindow)
    tightCanvas.draw(line, next: nil, elapsed: 2, style: style, tightMaxSpan: 600)
    let zeroGap = tightCanvas.main.frame.minX - tightCanvas.subtitle.frame.maxX
    #expect(abs(zeroGap) <= 0.5)

    // Increasing spacing from 0 to 4 must widen the gap by 4pt instead of being swallowed by a floor.
    style.spacing = 4
    tightCanvas.draw(line, next: nil, elapsed: 2, style: style, tightMaxSpan: 600)
    let fourGap = tightCanvas.main.frame.minX - tightCanvas.subtitle.frame.maxX
    #expect(abs(fourGap - 4) <= 0.5)

    // 2. Preview fixed-bounds layout must match the exact same zero-gap behavior.
    style.spacing = 0
    let previewCanvas = LyricCanvas(frame: CGRect(x: 0, y: 0, width: 268, height: 484), blendingMode: .withinWindow)
    previewCanvas.draw(line, next: nil, elapsed: 2, style: style)
    let previewZeroGap = previewCanvas.main.frame.minX - previewCanvas.subtitle.frame.maxX
    #expect(abs(previewZeroGap) <= 0.5)
}

@Test @MainActor func previewMaxSpanRespondsAcrossFullSliderRange() {
    var style = DesktopStyle()
    style.vertical = false
    style.backdrop = .darkGlass
    style.size = 18
    style.rows = .single

    let line = Line(
        start: 0, end: 5,
        words: [Word(start: 0, end: 5, text: "风吹过夏夜星光落在窗前")]
    )
    let previewCanvas = LyricCanvas(frame: CGRect(x: 0, y: 0, width: 268, height: 484), blendingMode: .withinWindow)

    style.maxSpanRatio = 0.70
    previewCanvas.draw(line, next: nil, elapsed: 2, style: style)
    let widthAt70 = previewCanvas.main.bounds.width

    style.maxSpanRatio = 0.90
    previewCanvas.draw(line, next: nil, elapsed: 2, style: style)
    let widthAt90 = previewCanvas.main.bounds.width

    // Slider range above 72% must continue widening the preview limit instead of clamping flat.
    #expect(widthAt90 > widthAt70)
}

@Test func lyricScheduleIntroAndInterludes() {
    let lines = [
        Line(start: 10, end: 14, words: [Word(start: 10, end: 14, text: "First line")]),
        Line(start: 16, end: 20, words: [Word(start: 16, end: 20, text: "Second line")]),
        Line(start: 30, end: 34, words: [Word(start: 30, end: 34, text: "Third line")]),
    ]

    let earlyIntro = LyricSchedule.decide(at: 3, in: lines)
    #expect(earlyIntro == LyricDecision(presentation: .hidden, nextWake: 7.5))

    let introCue = LyricSchedule.decide(at: 8, in: lines)
    #expect(introCue == LyricDecision(presentation: .cue(total: 2.5, remaining: 2), nextWake: 10))

    let active = LyricSchedule.decide(at: 11.5, in: lines)
    #expect(active == LyricDecision(presentation: .lyric(index: 0, nextIndex: 1, elapsed: 1.5), nextWake: 14))

    let shortGap = LyricSchedule.decide(at: 15, in: lines)
    #expect(shortGap == LyricDecision(presentation: .lyric(index: 0, nextIndex: 1, elapsed: 4), nextWake: 16))

    let longGapSilence = LyricSchedule.decide(at: 22, in: lines)
    #expect(longGapSilence == LyricDecision(presentation: .hidden, nextWake: 27.5))

    let longGapCue = LyricSchedule.decide(at: 28.5, in: lines)
    #expect(longGapCue == LyricDecision(presentation: .cue(total: 2.5, remaining: 1.5), nextWake: 30))

    let outro = LyricSchedule.decide(at: 35, in: lines)
    #expect(outro == LyricDecision(presentation: .hidden, nextWake: nil))
}

@Test func lyricSchedulePausedHoldsActiveOrRecentLine() {
    let lines = [
        Line(start: 10, end: 14, words: [Word(start: 10, end: 14, text: "First line")]),
        Line(start: 16, end: 20, words: [Word(start: 16, end: 20, text: "Second line")]),
        Line(start: 30, end: 34, words: [Word(start: 30, end: 34, text: "Third line")]),
    ]

    #expect(LyricSchedule.decidePaused(at: 3, in: lines) == .hidden)
    #expect(LyricSchedule.decidePaused(at: 8, in: lines) == .hidden)
    #expect(LyricSchedule.decidePaused(at: 11.5, in: lines) == .lyric(index: 0, nextIndex: 1, elapsed: 1.5))
    #expect(LyricSchedule.decidePaused(at: 22, in: lines) == .lyric(index: 1, nextIndex: 2, elapsed: 4))
    #expect(LyricSchedule.decidePaused(at: 28.5, in: lines) == .lyric(index: 1, nextIndex: 2, elapsed: 4))
    #expect(LyricSchedule.decidePaused(at: 35, in: lines) == .lyric(index: 2, nextIndex: nil, elapsed: 4))
    #expect(LyricSchedule.decidePaused(at: 1, in: []) == .hidden)
}

@Test @MainActor func pausedCanvasStopsSweepAnimationAndSoftensOpacity() {
    var style = DesktopStyle()
    style.karaoke = true
    style.opacity = 1.0
    let line = Line(
        start: 0, end: 6,
        words: [
            Word(start: 0, end: 3, text: "Hello "),
            Word(start: 3, end: 6, text: "world"),
        ])

    let canvas = LyricCanvas(frame: .zero, blendingMode: .withinWindow)
    canvas.draw(line, next: nil, elapsed: 2.0, style: style, tightMaxSpan: 600, paused: false)
    #expect(canvas.alphaValue == 1.0)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        #expect(canvas.main.hasActiveSweepAnimation)
    }

    canvas.draw(line, next: nil, elapsed: 2.0, style: style, tightMaxSpan: 600, paused: true)
    #expect(!canvas.main.hasActiveSweepAnimation)
    #expect(abs(canvas.alphaValue - LyricCanvas.pausedOpacityMultiplier) < 0.001)
}

@MainActor
private final class OverlayTestPlayerSource: PlayerSource {
    var onChange: ((PlaybackState) -> Void)?
    func start() {}
    func stop() {}
    func emit(_ state: PlaybackState) { onChange?(state) }
}

@Test @MainActor func engineOverlayUnifiesWaitingMissingAndPausedStates() async throws {
    let savedStyle = UserDefaults.standard.data(forKey: "desktopStyle")
    let savedOverlay = UserDefaults.standard.object(forKey: "overlayEnabled")
    defer {
        if let savedStyle {
            UserDefaults.standard.set(savedStyle, forKey: "desktopStyle")
        } else {
            UserDefaults.standard.removeObject(forKey: "desktopStyle")
        }
        if let savedOverlay {
            UserDefaults.standard.set(savedOverlay, forKey: "overlayEnabled")
        } else {
            UserDefaults.standard.removeObject(forKey: "overlayEnabled")
        }
    }

    let source = OverlayTestPlayerSource()
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
        "lyra-overlay-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let engine = Engine(source: source, store: LyricsStore(providers: [], directory: tempDir))
    var style = DesktopStyle()
    style.opacity = 1.0
    style.hideFullScreen = false
    style.hideOnCapture = false
    engine.desktop.style = style
    engine.overlayEnabled = true
    defer { engine.overlay.hide() }

    L10n.withLanguage(.zhHans) {
        engine.start()
        #expect(engine.overlay.activeMainText == "等待播放")
        #expect(!engine.overlay.hasTrack)
        #expect(engine.overlay.canvasAlpha == 1.0)
    }

    L10n.withLanguage(.en) {
        engine.refreshLocalization()
        #expect(engine.overlay.activeMainText == "Waiting for Playback")
    }

    // Track with no lyrics displays "Title — Artist · 未找到同步歌词" in both playing and paused states.
    let missingTrack = TrackInfo(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 269)
    source.emit(
        PlaybackState(
            status: .playing, track: missingTrack,
            clock: PlaybackClock(anchorPosition: 10, anchorHost: CACurrentMediaTime(), rate: 1)))
    let expectedMissingSuffix = L10n.string("status.notFound")
    for _ in 0..<50 where engine.overlay.activeMainText?.hasSuffix(expectedMissingSuffix) != true {
        try await Task.sleep(for: .milliseconds(15))
    }
    L10n.withLanguage(.zhHans) {
        engine.refreshLocalization()
        #expect(engine.overlay.activeMainText == "晴天 — 周杰伦 · 未找到同步歌词")
        #expect(engine.overlay.hasTrack)
        #expect(engine.overlay.canvasAlpha == 1.0)

        source.emit(
            PlaybackState(
                status: .paused, track: missingTrack,
                clock: PlaybackClock(anchorPosition: 10, anchorHost: CACurrentMediaTime(), rate: 0)))
        #expect(engine.overlay.activeMainText == "晴天 — 周杰伦 · 未找到同步歌词")
        #expect(abs(engine.overlay.canvasAlpha - LyricCanvas.pausedOpacityMultiplier) < 0.001)
    }
    L10n.withLanguage(.en) {
        engine.refreshLocalization()
        #expect(engine.overlay.activeMainText == "晴天 — 周杰伦 · No synced lyrics found")
    }

    // Track with lyrics keeps the active line when paused, stops sweep animation, and dims opacity.
    let syncedTrack = TrackInfo(
        title: "夜曲", artist: "周杰伦", album: "十一月的萧邦", duration: 226,
        embedded: "[00:05.00]一群嗜血的蚂蚁\n[00:12.00]被腐肉所吸引"
    )
    source.emit(
        PlaybackState(
            status: .playing, track: syncedTrack,
            clock: PlaybackClock(anchorPosition: 7, anchorHost: CACurrentMediaTime(), rate: 1)))
    for _ in 0..<50 where engine.lyrics == nil {
        try await Task.sleep(for: .milliseconds(15))
    }
    source.emit(
        PlaybackState(
            status: .paused, track: syncedTrack,
            clock: PlaybackClock(anchorPosition: 7, anchorHost: CACurrentMediaTime(), rate: 0)))
    #expect(engine.overlay.activeMainText == "一群嗜血的蚂蚁")
    #expect(!engine.overlay.hasActiveSweepAnimation)
    #expect(abs(engine.overlay.canvasAlpha - LyricCanvas.pausedOpacityMultiplier) < 0.001)

    // Stopping returns to "等待播放" at normal opacity.
    L10n.withLanguage(.zhHans) {
        source.emit(PlaybackState(status: .stopped, track: nil))
        #expect(engine.overlay.activeMainText == "等待播放")
        #expect(engine.overlay.canvasAlpha == 1.0)
    }

    // Hiding the menu bar icon prevents losing all settings entry points when closing the mini card.
    let card = MiniCardController(engine: engine)
    card.show()
    engine.desktop.style.showMenuBarIcon = false
    engine.overlayEnabled = false
    #expect(!engine.overlayEnabled)
    card.close()
    #expect(engine.overlayEnabled)
}

@Test func announcePreemptedByActiveLyric() {
    let lines = [
        Line(start: 5, end: 9, words: [Word(start: 5, end: 9, text: "Hello")]),
        Line(start: 75.96, end: 79, words: [Word(start: 75.96, end: 79, text: "Mid-song")]),
    ]
    #expect(LyricSchedule.shouldShowAnnounce(remaining: 1.5, at: 1, in: nil))
    #expect(LyricSchedule.shouldShowAnnounce(remaining: 1.5, at: 1, in: lines))
    #expect(!LyricSchedule.shouldShowAnnounce(remaining: 1.5, at: 6, in: lines))
    #expect(!LyricSchedule.shouldShowAnnounce(remaining: 0, at: 1, in: lines))
    #expect(abs(LyricSchedule.announceWakeDelay(remaining: 2.4, at: 75.95, in: lines) - 0.01) < 0.001)
    #expect(LyricSchedule.announceWakeDelay(remaining: 2.4, at: 1, in: lines) == 2.4)
}

@Test @MainActor func cueDotsLayerLayout() {
    var style = DesktopStyle()
    let layer = CueDotsLayer()
    layer.configure(style: style, scale: 2, total: 2.5, remaining: 1.5)
    #expect(layer.bounds.width > layer.bounds.height)
    #expect(layer.sublayers?.count == 3)

    style.vertical = true
    layer.configure(style: style, scale: 2, total: 2.5, remaining: 1.0)
    #expect(layer.bounds.height > layer.bounds.width)
    #expect(layer.sublayers?.count == 3)
}

extension Array where Element == WrappedSegment {
    fileprivate var joinedTextIgnoringBreaks: String {
        map(\.text).joined(separator: " ")
    }
}

@Test func sameRecording() {
    let a = TrackInfo(title: "Song", artist: "Artist", album: "Album", duration: 200.45)
    var b = TrackInfo(title: "SONG", artist: "Artist", album: "Album - Single", duration: 200.7, spotifyID: "123")
    #expect(a.sameRecording(as: b))
    b.title += " (Live)"
    #expect(!a.sameRecording(as: b))
    b.title = "Song"
    b.duration += 5
    #expect(!a.sameRecording(as: b))
}

private struct Stub: LyricsProvider {
    var name: String
    func fetch(_ track: TrackInfo) async throws -> Lyrics? {
        if track.title.isEmpty { return nil }
        return Lyrics(lines: LRCParser.parse("[00:01]Example", duration: 5), source: name, fetchedAt: Date())
    }
}

@Test func libraryActions() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let song = TrackInfo(title: "Song", artist: "A", album: "B", duration: 15)
    let store = LyricsStore(providers: [Stub(name: "One"), Stub(name: "Two")], directory: dir)
    let choices = try await store.search(song)
    #expect(choices.map(\.source) == ["One", "Two"])
    try await store.lock(choices[1], for: song)
    _ = try await store.lyrics(for: song, forceRefresh: true)
    let report = try await store.summary()
    #expect(report.count == 1 && report.bytes > 0)
    try await store.clearAutomatic()
    let locked = try await store.lyrics(for: song, forceRefresh: false, pinned: true)
    #expect(locked?.source == "Two")
    #expect(try await store.summary().count == 0)
}

@Test func qqResponse() throws {
    let data = Data(#"{"code":0,"lyric":"[00:02]word &amp; word","trans":"[00:02]译文"}"#.utf8)
    let result = try QQMusic().parse(data, duration: 10)
    #expect(result?.lines.first?.text == "word & word")
    #expect(result?.lines.first?.translation == "译文")
    #expect(throws: Error.self) { try QQMusic().parse(Data(#"{"code":-1310}"#.utf8), duration: 10) }
}

private struct Miss: LyricsProvider {
    let name = "Empty"
    func fetch(_ track: TrackInfo) async throws -> Lyrics? { nil }
}

@Test func recoverMissing() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let track = TrackInfo(title: "Rare", artist: "Demo", album: "B", duration: 30)
    let first = LyricsStore(providers: [Miss()], directory: dir)
    _ = try await first.lyrics(for: track, forceRefresh: false)
    #expect(try await first.summary().missing == 1)
    let later = LyricsStore(providers: [Stub(name: "First"), Stub(name: "Second")], directory: dir)
    #expect(try await later.retryMissing().found == 1)
    #expect(try await later.summary().missing == 0)
    let result = try await later.lyrics(for: track, forceRefresh: false)
    #expect(result?.source == "First")
}

@Test func shareEditsBetweenPlayers() throws {
    let name = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: name))
    defer { prefs.removePersistentDomain(forName: name) }
    let a = TrackInfo(title: "Song", artist: "A", album: "Album", duration: 100.499).resolved(in: prefs)
    let b = TrackInfo(title: "Song", artist: "A", album: "Single", duration: 100.501, spotifyID: "abc").resolved(
        in: prefs)
    #expect(a.cacheKey == b.cacheKey)
    let concert = TrackInfo(title: "Song", artist: "A", album: "Live", duration: 100.501).resolved(in: prefs)
    #expect(concert.cacheKey != a.cacheKey)
}
