import AppKit
import QuartzCore

@MainActor
final class OverlayController {
    private struct RenderKey: Equatable {
        enum Content: Equatable {
            case lyric(Line, String?)
            case status(String)
            case cue(Double)
        }
        let content: Content
        let paused: Bool
        let style: DesktopStyle
        let screenKey: String
        let backingScale: CGFloat
        let lightAppearance: Bool
    }

    private struct RenderSnapshot {
        let key: RenderKey
        let elapsed: Double
        let timestamp: CFTimeInterval
    }

    private let panel = OverlayPanel()
    private let view = LyricCanvas(frame: .zero)
    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var defaultObservers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var presentation: NSKeyValueObservation?
    private nonisolated(unsafe) var appearanceObservation: NSKeyValueObservation?
    var onScreenMove: (() -> Void)?
    var onEnvironmentChange: (() -> Void)?
    var isVisible: Bool { isShowing && panel.isVisible }
    var activeMainText: String? { isShowing ? view.activeMainText : nil }
    var canvasAlpha: CGFloat { view.alphaValue }
    var hasActiveSweepAnimation: Bool { view.main.hasActiveSweepAnimation }
    private(set) var drawCount = 0
    var enabled = true { didSet { if !enabled { hide() } } }
    var style = DesktopStyle.load() {
        didSet {
            // Re-anchor from the current visible frame when switching alignment in the same orientation
            // so lyrics remain in place while locking the newly selected edge.
            if oldValue.align != style.align, oldValue.vertical == style.vertical,
                panel.isVisible, !isDragging, let screen = activeScreen
            {
                positions.save(
                    panel.frame, in: screen.visibleFrame, screen: screen.displayKey, vertical: style.vertical,
                    align: style.align)
            }
            panel.ignoresMouseEvents = isShowing ? style.locked : true
            panel.sharingType = style.hideOnCapture ? .none : .readOnly
            panel.hasShadow = style.backdrop != .none
            if panel.isVisible { panel.invalidateShadow() }
            if oldValue != style { lastRender = nil }
        }
    }
    private let positions = PanelPositions()
    private let pointer = PointerFade()
    let hoverBar = HoverBarController()
    var hasTrack = false
    private var isShowing = false
    private var isDragging = false
    private var fadeToken = 0
    private var lastRender: RenderSnapshot?
    private var selected: String? {
        get { UserDefaults.standard.string(forKey: "selectedDisplay") }
        set { UserDefaults.standard.set(newValue, forKey: "selectedDisplay") }
    }
    var targetScreen: NSScreen? {
        NSScreen.screens.first { $0.displayKey == selected } ?? NSScreen.main
    }
    private var activeScreen: NSScreen? {
        if panel.frame != .zero {
            let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            if let hit = NSScreen.screens.first(where: { $0.frame.contains(center) }) { return hit }
        }
        return panel.screen ?? targetScreen
    }

    func select(_ screen: NSScreen) {
        selected = screen.displayKey
        lastRender = nil
        onEnvironmentChange?()
    }

    init() {
        panel.contentView = view
        panel.sharingType = style.hideOnCapture ? .none : .readOnly
        panel.ignoresMouseEvents = style.locked
        panel.hasShadow = style.backdrop != .none
        view.onDragStart = { [weak self] in
            guard let self else { return }
            self.isDragging = true
            self.hoverBar.isSuppressed = true
            self.pointer.stop(restoreAlpha: true)
        }
        view.moved = { [weak self] in
            guard let self else { return }
            self.isDragging = false
            self.hoverBar.isSuppressed = false
            self.lastRender = nil
            guard let screen = self.activeScreen else { return }
            let clampedOrigin = PanelPositions.clamped(
                origin: self.panel.frame.origin, size: self.panel.frame.size, in: screen.visibleFrame)
            self.panel.setFrameOrigin(clampedOrigin)
            self.positions.save(
                self.panel.frame, in: screen.visibleFrame, screen: screen.displayKey, vertical: self.style.vertical,
                align: self.style.align)
            self.selected = screen.displayKey
            self.syncFloatingTools(forceBarReposition: true)
            self.onScreenMove?()
            self.onEnvironmentChange?()
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
        ] {
            workspaceObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onEnvironmentChange?() }
                })
        }
        presentation = NSApp.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in
            Task { @MainActor in self?.onEnvironmentChange?() }
        }
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.onEnvironmentChange?() }
        }
        defaultObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.lastRender = nil
                    self?.onEnvironmentChange?()
                }
            })
    }

    deinit {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { workspaceCenter.removeObserver(observer) }
        for observer in defaultObservers { NotificationCenter.default.removeObserver(observer) }
        presentation?.invalidate()
        appearanceObservation?.invalidate()
    }

    func show(current line: Line, next: Line?, elapsed: Double, paused: Bool = false) {
        guard !isDragging, let screen = targetScreen, prepareForDisplay(on: screen) else { return }
        let now = CACurrentMediaTime()
        let key = RenderKey(
            content: .lyric(line, next?.text),
            paused: paused,
            style: style,
            screenKey: screen.displayKey,
            backingScale: screen.backingScaleFactor,
            lightAppearance: view.isLightAppearance
        )
        // Skip rebuilding layers and CoreAnimation sweeps when app-switch notifications fire mid-line.
        if isShowing, panel.isVisible, let last = lastRender, last.key == key {
            let withinTolerance =
                paused
                ? abs(elapsed - last.elapsed) < 0.01
                : abs(elapsed - (last.elapsed + (now - last.timestamp))) < 0.08
            if withinTolerance {
                syncFloatingTools(forceBarReposition: false)
                return
            }
        }

        let frame = screen.visibleFrame
        let maxSpan = max(
            180, floor((style.vertical ? frame.height : frame.width) * CGFloat(style.maxSpanRatio)))
        let size = view.draw(
            line, next: next, elapsed: elapsed, style: style,
            tightMaxSpan: maxSpan, backingScale: screen.backingScaleFactor, paused: paused
        )
        drawCount += 1
        lastRender = RenderSnapshot(key: key, elapsed: elapsed, timestamp: now)
        applyTightFrame(size: size, on: screen)
        finishDisplay()
    }

    func showStatus(_ text: String, paused: Bool = false) {
        guard !isDragging, let screen = targetScreen, prepareForDisplay(on: screen) else { return }
        let key = RenderKey(
            content: .status(text),
            paused: paused,
            style: style,
            screenKey: screen.displayKey,
            backingScale: screen.backingScaleFactor,
            lightAppearance: view.isLightAppearance
        )
        if isShowing, panel.isVisible, let last = lastRender, last.key == key {
            syncFloatingTools(forceBarReposition: false)
            return
        }

        let frame = screen.visibleFrame
        let maxSpan = max(
            180, floor((style.vertical ? frame.height : frame.width) * CGFloat(style.maxSpanRatio)))
        let statusLine = Line(start: 0, end: 1, words: [Word(start: 0, end: 1, text: text)])
        let size = view.draw(
            statusLine, next: nil, elapsed: 0, style: style,
            tightMaxSpan: maxSpan, backingScale: screen.backingScaleFactor,
            paused: paused, convertScript: false
        )
        drawCount += 1
        lastRender = RenderSnapshot(key: key, elapsed: 0, timestamp: CACurrentMediaTime())
        applyTightFrame(size: size, on: screen)
        finishDisplay()
    }

    func showCue(total: Double, remaining: Double) {
        guard !isDragging, let screen = targetScreen, prepareForDisplay(on: screen) else { return }
        let now = CACurrentMediaTime()
        let elapsed = max(0, total - remaining)
        let key = RenderKey(
            content: .cue(total),
            paused: false,
            style: style,
            screenKey: screen.displayKey,
            backingScale: screen.backingScaleFactor,
            lightAppearance: view.isLightAppearance
        )
        if isShowing, panel.isVisible, let last = lastRender, last.key == key,
            abs(elapsed - (last.elapsed + (now - last.timestamp))) < 0.08
        {
            syncFloatingTools(forceBarReposition: false)
            return
        }

        let size = view.drawCue(
            total: total, remaining: remaining, style: style, tight: true, backingScale: screen.backingScaleFactor)
        drawCount += 1
        lastRender = RenderSnapshot(key: key, elapsed: elapsed, timestamp: now)
        applyTightFrame(size: size, on: screen)
        finishDisplay()
    }

    func hide() {
        view.cancelDrag()
        isDragging = false
        hoverBar.isSuppressed = false
        pointer.stop(restoreAlpha: false)
        hoverBar.stop()
        fadeToken += 1
        let token = fadeToken
        isShowing = false
        lastRender = nil
        // Immediately stop intercepting clicks so a fading-out lyric panel never blocks underlying apps.
        panel.ignoresMouseEvents = true
        guard panel.isVisible else { return }
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2
        if duration == 0 {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = duration
                panel.animator().alphaValue = 0
            },
            completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.fadeToken == token, !self.isShowing else { return }
                    self.panel.orderOut(nil)
                }
            })
    }

    private func applyTightFrame(size: CGSize, on screen: NSScreen) {
        let frame = screen.visibleFrame
        let clampedSize = CGSize(width: min(size.width, frame.width), height: min(size.height, frame.height))
        let origin =
            positions.origin(
                in: frame, size: clampedSize, screen: screen.displayKey, vertical: style.vertical, align: style.align)
            ?? PanelPositions.defaultOrigin(in: frame, size: clampedSize, vertical: style.vertical)
        let sizeChanged =
            abs(panel.frame.width - clampedSize.width) > 0.5 || abs(panel.frame.height - clampedSize.height) > 0.5
        panel.hasShadow = style.backdrop != .none
        panel.setFrame(NSRect(origin: origin, size: clampedSize), display: false)
        view.frame = NSRect(origin: .zero, size: clampedSize)
        if sizeChanged && panel.hasShadow {
            panel.invalidateShadow()
        }
    }

    private func prepareForDisplay(on screen: NSScreen) -> Bool {
        let capturing = ScreenCapture.isActive
        guard enabled, !style.hidden(fullScreen: screen.isShowingFullScreenApp, capturing: capturing) else {
            hide()
            return false
        }
        return true
    }

    private func finishDisplay() {
        fadeToken += 1
        let needsReveal = !isShowing || !panel.isVisible
        let wasOrderedOut = !panel.isVisible
        isShowing = true
        panel.ignoresMouseEvents = style.locked
        panel.hasShadow = style.backdrop != .none
        if wasOrderedOut {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            if panel.hasShadow { panel.invalidateShadow() }
        }
        syncFloatingTools(forceBarReposition: false)
        guard needsReveal, !pointer.isFaded else { return }
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
        if duration == 0 {
            panel.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = 1
        }
    }

    private func syncFloatingTools(forceBarReposition: Bool) {
        let screenArea = panel.convertToScreen(view.activeArea(for: style))
        pointer.update(panel: panel, area: screenArea, enabled: style.shouldFade(near: true))
        let visibleFrame = (panel.screen ?? targetScreen)?.visibleFrame ?? .zero
        let lightBar = style.backdrop == .adaptiveGlass && view.isLightAppearance
        hoverBar.update(
            area: screenArea,
            screenFrame: visibleFrame,
            vertical: style.vertical,
            align: style.align,
            locked: style.locked,
            hasTrack: hasTrack,
            hideOnCapture: style.hideOnCapture,
            lightAppearance: lightBar,
            enabled: style.hoverAction == .controls,
            forceReposition: forceBarReposition
        )
    }

    func resetPosition() {
        guard let screen = targetScreen else { return }
        positions.reset(screen: screen.displayKey, vertical: style.vertical)
        lastRender = nil
        onEnvironmentChange?()
    }
}
