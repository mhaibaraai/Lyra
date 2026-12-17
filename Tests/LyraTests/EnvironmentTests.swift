import AppKit
import Testing

@testable import Lyra

@Test func displayMemory() throws {
    let id = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: id))
    defer { defaults.removePersistentDomain(forName: id) }
    let positions = PanelPositions(defaults: defaults)
    let frame = CGRect(x: 1800, y: 0, width: 1200, height: 900)

    // 1. Horizontal left-aligned anchor locks minX as lyric grows from 260pt to 520pt.
    let shortHoriz = CGRect(x: 1840, y: 80, width: 260, height: 90)
    positions.save(shortHoriz, in: frame, screen: "second", vertical: false, align: 0)
    let wideOrigin = try #require(
        positions.origin(in: frame, size: CGSize(width: 520, height: 90), screen: "second", vertical: false, align: 0))
    #expect(wideOrigin.x == 1840)

    // 2. Vertical centered lyric dragged all the way to the TOP edge stays at the TOP edge (no air-wall snap-back).
    let topVertical = CGRect(x: 2880, y: 600, width: 100, height: 300)  // maxY == 900 == frame.maxY
    positions.save(topVertical, in: frame, screen: "second", vertical: true, align: 1)
    let restoredTop = try #require(
        positions.origin(in: frame, size: topVertical.size, screen: "second", vertical: true, align: 1))
    #expect(restoredTop.y == 600)
    // When a taller line arrives, it soft-clamps inside the screen without corrupting the saved anchor.
    let tallerOrigin = try #require(
        positions.origin(in: frame, size: CGSize(width: 100, height: 420), screen: "second", vertical: true, align: 1))
    #expect(tallerOrigin.y + 420 <= frame.maxY)
    // Returning to a shorter line restores the user's exact top anchor.
    let restoredAgain = try #require(
        positions.origin(in: frame, size: topVertical.size, screen: "second", vertical: true, align: 1))
    #expect(restoredAgain.y == 600)

    // 3. Preserves relative screen offset when display shifts to origin (0, 0).
    let shifted = try #require(
        positions.origin(
            in: frame.offsetBy(dx: -1800, dy: 0), size: shortHoriz.size, screen: "second", vertical: false, align: 0))
    #expect(shifted == CGPoint(x: 40, y: 80))
    #expect(positions.origin(in: frame, size: shortHoriz.size, screen: "first", vertical: false, align: 0) == nil)
}

@Test @MainActor func tightFitWindowPreventsInputBlockingAndRespectsMaxSpan() {
    var style = DesktopStyle()
    style.backdrop = .darkGlass
    style.size = 18
    style.align = 0

    let canvas = LyricCanvas(frame: .zero, blendingMode: .withinWindow)
    let shortLine = Line(
        start: 0, end: 4,
        words: [Word(start: 0, end: 4, text: "Baby you light up my world like nobody else")],
        translation: "宝贝没有人能像你那样把我的世界点亮"
    )
    // Tight-fit glass window has ZERO outer shadow border (uses native NSWindow shadow instead),
    // hugging the ~410pt lyric capsule directly instead of creating a 960pt click-eating wall!
    let tightSize = canvas.draw(shortLine, next: nil, elapsed: 2, style: style, tightMaxSpan: 1000)
    #expect(tightSize.width < 440)
    #expect(tightSize.height < 90)
    #expect(canvas.activeArea(for: style) == CGRect(origin: .zero, size: tightSize))

    // Narrowing maxSpan forces smart wrapping cleanly within the requested width without overflowing.
    let narrowSize = canvas.draw(shortLine, next: nil, elapsed: 2, style: style, tightMaxSpan: 280)
    #expect(narrowSize.width <= 284)
    #expect(narrowSize.height > tightSize.height)
    #expect(canvas.activeArea(for: style) == CGRect(origin: .zero, size: narrowSize))
}

@Test @MainActor func overlaySkipsRedundantRedrawOnSameLineRefresh() {
    let overlay = OverlayController()
    let line = Line(start: 0, end: 10, words: [Word(start: 0, end: 10, text: "Stay steady")])
    overlay.show(current: line, next: nil, elapsed: 1.0)
    let firstCount = overlay.drawCount
    #expect(firstCount == 1)

    // Simulated foreground app switch refreshing the exact same lyric line does not rebuild layers/animations.
    overlay.show(current: line, next: nil, elapsed: 1.01)
    #expect(overlay.drawCount == firstCount)

    // Seeking or switching lines triggers an immediate redraw.
    overlay.show(current: line, next: nil, elapsed: 4.5)
    #expect(overlay.drawCount == firstCount + 1)

    // Adjusting maxSpanRatio invalidates the render cache and triggers an immediate redraw.
    overlay.style.maxSpanRatio = 0.45
    overlay.show(current: line, next: nil, elapsed: 4.51)
    #expect(overlay.drawCount == firstCount + 2)
    overlay.hide()
}

@Test func hideNonMusic() {
    #expect(MediaFilter.skip(title: "Episode", artist: "A", info: "spotify:episode:123"))
    #expect(MediaFilter.skip(title: "Campaign", artist: "", info: "spotify:ad:456"))
    #expect(MediaFilter.skip(title: "Song (Instrumental)", artist: "B", info: ""))
    #expect(MediaFilter.skip(title: "曲名（纯音乐）", artist: "B", info: ""))
    #expect(MediaFilter.skip(title: "曲名", artist: "A", info: "Podcast"))
    #expect(!MediaFilter.skip(title: "Radio Advertisement Blues", artist: "B", info: "spotify:track:123"))
    #expect(!MediaFilter.skip(title: "伴奏者", artist: "A", info: ""))
}

@Test func deviceSpecificTiming() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let a = DeviceTiming(key: "speakers", defaults: defaults)
    let b = DeviceTiming(key: "headphones", defaults: defaults)
    a.adjustment = -30
    b.adjustment = 90
    b.automatic = true
    #expect(a.total(detected: 0.08) == -0.03)
    #expect(abs(b.total(detected: 0.1) - 0.19) < 0.001)
    #expect(DeviceTiming(key: "speakers", defaults: defaults).adjustment == -30)
    #expect(!a.automatic)
}

@Test func hoverFadeAndAdaptiveInks() {
    var style = DesktopStyle()
    #expect(!style.shouldFade(near: true))
    style.hoverAction = .fade
    #expect(style.shouldFade(near: true))
    var unlocked = style
    unlocked.locked = false
    #expect(!unlocked.shouldFade(near: true))
    #expect(!style.shouldFade(near: false))

    let lightInks = style.resolvedInks(lightGlass: true)
    #expect(lightInks.sung.luminance < 0.2)
    let darkInks = style.resolvedInks(lightGlass: false)
    #expect(darkInks.sung == style.sung)
}

@Test @MainActor func pointerFadeAndHoverBarFeel() {
    let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let lyricArea = CGRect(x: 420, y: 80, width: 600, height: 90)

    // 1. PointerFade enter / leave cycle
    let panel = OverlayPanel()
    panel.setFrame(lyricArea, display: false)
    let fade = PointerFade()
    fade.update(panel: panel, area: lyricArea, enabled: true, pointer: CGPoint(x: 100, y: 500), animated: false)
    fade.evaluatePointer(at: CGPoint(x: 720, y: 120), animated: false)
    #expect(fade.isFaded)
    #expect(panel.alphaValue == 0)
    fade.evaluatePointer(at: CGPoint(x: 100, y: 500), animated: false)
    #expect(!fade.isFaded)
    #expect(panel.alphaValue == 1)
    fade.stop()

    // 2. HoverBarController show above lyric, stay steady when aiming at bar, realign on shift/collision, and hide
    let bar = HoverBarController()
    bar.update(
        area: lyricArea, screenFrame: screenFrame, vertical: false, align: 1,
        locked: true, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: 100, y: 500))
    bar.evaluatePointer(at: CGPoint(x: 100, y: 500), immediateHide: true)
    #expect(!bar.isBarVisible)

    // Enter lyric area -> bar appears centered right above lyric without overlapping
    bar.evaluatePointer(at: CGPoint(x: 720, y: 120))
    #expect(bar.isBarVisible)
    #expect(bar.barFrame.minY >= lyricArea.maxY)
    let initialOrigin = bar.barFrame.origin

    // While cursor sits directly on the bar and lyric shrinks slightly nearby -> bar stays steady for clicking
    let barCenter = CGPoint(x: bar.barFrame.midX, y: bar.barFrame.midY)
    let shorterArea = CGRect(x: 520, y: 95, width: 400, height: 60)
    bar.update(
        area: shorterArea, screenFrame: screenFrame, vertical: false, align: 1,
        locked: true, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: barCenter)
    #expect(bar.barFrame.origin == initialOrigin)

    // When lyric shifts horizontally (e.g. switched/moved lyric) -> bar immediately realigns instead of stranding
    let shiftedArea = CGRect(x: 860, y: 80, width: 460, height: 90)
    bar.update(
        area: shiftedArea, screenFrame: screenFrame, vertical: false, align: 1,
        locked: true, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: 1090, y: 120))
    #expect(abs(bar.barFrame.midX - shiftedArea.midX) <= 1)

    // When a taller wrapped lyric would overlap the bar -> bar nudges up clear of the lyric
    let tallWrappedArea = CGRect(x: 860, y: 80, width: 460, height: 150)
    bar.update(
        area: tallWrappedArea, screenFrame: screenFrame, vertical: false, align: 1,
        locked: true, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: bar.barFrame.midX, y: bar.barFrame.midY))
    #expect(bar.barFrame.minY >= tallWrappedArea.maxY)

    // Left-aligned lyrics anchor bar to leading edge so short/long lines do not jump horizontally
    let leftShort = CGRect(x: 120, y: 80, width: 200, height: 70)
    bar.update(
        area: leftShort, screenFrame: screenFrame, vertical: false, align: 0,
        locked: true, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: 200, y: 110))
    let leftX = bar.barFrame.minX
    let leftLong = CGRect(x: 120, y: 80, width: 680, height: 70)
    bar.update(
        area: leftLong, screenFrame: screenFrame, vertical: false, align: 0,
        locked: true, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: 300, y: 110))
    #expect(bar.barFrame.minX == leftX)

    // Suppressing bar during drag keeps it hidden even if a lyric line updates mid-drag,
    // then forceReposition immediately realigns it to the dropped area on release.
    bar.isSuppressed = true
    #expect(!bar.isBarVisible)
    let midDragArea = CGRect(x: 300, y: 420, width: 320, height: 70)
    bar.update(
        area: midDragArea, screenFrame: screenFrame, vertical: false, align: 0,
        locked: false, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: 420, y: 450))
    #expect(!bar.isBarVisible)

    bar.isSuppressed = false
    let droppedArea = CGRect(x: 60, y: 50, width: 320, height: 70)
    bar.update(
        area: droppedArea, screenFrame: screenFrame, vertical: false, align: 0,
        locked: false, hasTrack: true, hideOnCapture: true, lightAppearance: false, enabled: true,
        pointer: CGPoint(x: 180, y: 80), forceReposition: true)
    #expect(bar.isBarVisible)
    #expect(abs(bar.barFrame.minX - droppedArea.minX) <= 1)
    #expect(bar.barFrame.minY >= droppedArea.maxY)

    // Drag start hides bar immediately
    bar.hideImmediately()
    #expect(!bar.isBarVisible)
    bar.stop()
}

@Test @MainActor func menuPopupAdaptsAllFourDirections() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let menuSize = CGSize(width: 260, height: 280)

    // Bottom center (typical desktop lyrics position) -> opens ABOVE bar, fully inside screen
    let bottomAnchor = CGRect(x: 680, y: 110, width: 32, height: 24)
    let bottomOrigin = StatusItemController.menuPopupOrigin(
        menuSize: menuSize, anchorScreen: bottomAnchor, screenFrame: screen)
    #expect(bottomOrigin.y - menuSize.height >= bottomAnchor.maxY)
    #expect(bottomOrigin.y <= screen.maxY)

    // Top right -> opens BELOW bar and aligns RIGHT edge inside screen
    let topRightAnchor = CGRect(x: 1380, y: 840, width: 32, height: 24)
    let topRightOrigin = StatusItemController.menuPopupOrigin(
        menuSize: menuSize, anchorScreen: topRightAnchor, screenFrame: screen)
    #expect(topRightOrigin.y <= topRightAnchor.minY)
    #expect(topRightOrigin.y - menuSize.height >= screen.minY)
    #expect(topRightOrigin.x + menuSize.width <= screen.maxX)

    // Bottom right -> opens ABOVE bar and aligns RIGHT edge inside screen
    let bottomRightAnchor = CGRect(x: 1380, y: 90, width: 32, height: 24)
    let bottomRightOrigin = StatusItemController.menuPopupOrigin(
        menuSize: menuSize, anchorScreen: bottomRightAnchor, screenFrame: screen)
    #expect(bottomRightOrigin.y - menuSize.height >= bottomRightAnchor.maxY)
    #expect(bottomRightOrigin.x + menuSize.width <= screen.maxX)

    // Top left -> opens BELOW bar and aligns LEFT edge inside screen
    let topLeftAnchor = CGRect(x: 20, y: 840, width: 32, height: 24)
    let topLeftOrigin = StatusItemController.menuPopupOrigin(
        menuSize: menuSize, anchorScreen: topLeftAnchor, screenFrame: screen)
    #expect(topLeftOrigin.y <= topLeftAnchor.minY)
    #expect(topLeftOrigin.x >= screen.minX)
}

@Test @MainActor func statusBarIconIsTemplateWithTransparentBackground() {
    let image = StatusBarIcon.makeImage()
    #expect(image.isTemplate)
    #expect(image.size == StatusBarIcon.defaultSize)
    #expect(image.accessibilityDescription == "Lyra")

    let px = 36
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = image.size

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    NSGraphicsContext.restoreGraphicsState()

    // Corners must stay fully transparent (no opaque app-icon card background).
    for (x, y) in [(0, 0), (px - 1, 0), (0, px - 1), (px - 1, px - 1)] {
        #expect((rep.colorAt(x: x, y: y)?.alphaComponent ?? 1) == 0)
    }

    // Center silhouette must contain opaque foreground pixels.
    var opaquePixels = 0
    for y in 0..<px {
        for x in 0..<px {
            if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                opaquePixels += 1
            }
        }
    }
    #expect(opaquePixels > 100)
    #expect(opaquePixels < px * px / 2)
}

@Test func skipPlaceholderLyrics() async throws {
    let track = TrackInfo(title: "Piano", artist: "A", album: "B", duration: 60, embedded: "[00:00]纯音乐，请欣赏")
    let store = LyricsStore(providers: [])
    let lyrics = try await store.lyrics(for: track, forceRefresh: false)
    #expect(lyrics == nil)
    var normal = track
    normal.embedded = "[00:00]Instrumental\n[00:12]Real lyric"
    let song = try await store.lyrics(for: normal, forceRefresh: false)
    #expect(song?.lines.count == 2)
}
