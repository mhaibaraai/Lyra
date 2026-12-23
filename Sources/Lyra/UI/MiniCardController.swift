import AppKit
import SwiftUI

@MainActor
final class MiniCardController: NSObject, NSWindowDelegate, ObservableObject {
    private static let autosaveName = "LyraMiniCardWindow"
    private static let defaultSide: CGFloat = 300
    private static let minSide: CGFloat = 220

    var onSearch: (() -> Void)?
    var onSettings: (() -> Void)?

    private unowned let engine: Engine
    private let chrome = MiniCardChromeState()
    private var window: MiniCardWindow?
    private var coverRect: CGRect = .zero
    private var controlsLocked = false
    private var menuOpen = false
    private var expandedExtraHeight: CGFloat = 220
    private nonisolated(unsafe) var eventMonitors: [Any] = []
    private nonisolated(unsafe) var hideTimer: Timer?

    // User intent survives temporary suppression by the system screenshot tool.
    @Published private(set) var isOpen = false

    init(engine: Engine) {
        self.engine = engine
        super.init()
    }

    deinit {
        for monitor in eventMonitors { NSEvent.removeMonitor(monitor) }
        hideTimer?.invalidate()
    }

    func toggle() {
        if isOpen {
            close()
        } else {
            show()
        }
    }

    func show() {
        let win = ensureWindow()
        applyWindowBehavior(win)
        isOpen = true
        applyStyle(engine.desktop.style)
    }

    func bringToFrontIfVisible() -> Bool {
        guard let win = window, win.isVisible else { return false }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        return true
    }

    func close() {
        window?.orderOut(nil)
        handleHidden()
    }

    func applyStyle(_ style: DesktopStyle, capturing: Bool = ScreenCapture.isActive) {
        guard let win = window, isOpen else { return }
        win.sharingType = style.hideOnCapture ? .none : .readOnly
        let shouldDisplay = !style.hidden(fullScreen: false, capturing: capturing)
        guard shouldDisplay != engine.isMiniCardVisible else { return }
        if shouldDisplay {
            engine.isMiniCardVisible = true
            win.orderFrontRegardless()
            installMonitorsIfNeeded()
            updateChrome(forMouse: NSEvent.mouseLocation, animated: false)
        } else {
            win.orderOut(nil)
            suspend()
        }
    }

    func windowWillClose(_ notification: Notification) {
        handleHidden()
    }

    func windowDidResize(_ notification: Notification) {
        guard let win = window else { return }
        let contentSize = win.contentLayoutRect.size
        if case .verticalSplit(let side) = MiniCardLayout.resolve(for: contentSize) {
            let extra = contentSize.height - side
            if extra >= 120 { expandedExtraHeight = extra }
        }
        updateChrome(forMouse: NSEvent.mouseLocation, animated: false)
    }

    private func handleHidden() {
        isOpen = false
        suspend()
        if !engine.desktop.style.showMenuBarIcon && !engine.overlayEnabled {
            engine.overlayEnabled = true
        }
    }

    private func suspend() {
        removeMonitors()
        hideTimer?.invalidate()
        hideTimer = nil
        if chrome.pointerInCover { chrome.pointerInCover = false }
        if chrome.controlsVisible { chrome.controlsVisible = false }
        engine.isMiniCardVisible = false
    }

    private func ensureWindow() -> MiniCardWindow {
        if let window { return window }
        let actions = MiniCardActions(
            onTogglePlayPause: { [weak self] in self?.engine.togglePlayPause() },
            onPreviousTrack: { [weak self] in self?.engine.previousTrack() },
            onNextTrack: { [weak self] in self?.engine.nextTrack() },
            onSeek: { [weak self] seconds in self?.engine.seek(to: seconds) },
            onToggleLyrics: { [weak self] in self?.toggleLyricsExpansion() },
            onTogglePin: { [weak self] in self?.togglePinned() },
            onSearch: { [weak self] in self?.onSearch?() },
            onImport: { [weak self] in self?.engine.importLyrics() },
            onShowMoreMenu: { [weak self] in self?.showMoreMenu() },
            onHoverRegionChange: { [weak self] rect in
                self?.coverRect = rect
                DispatchQueue.main.async {
                    self?.updateChrome(forMouse: NSEvent.mouseLocation, animated: false)
                }
            },
            onControlsLockChange: { [weak self] locked in
                self?.controlsLocked = locked
                DispatchQueue.main.async {
                    self?.updateChrome(forMouse: NSEvent.mouseLocation, animated: true)
                }
            }
        )

        let rootView = MiniCardView(model: engine.miniCardModel, chrome: chrome, actions: actions)
        let hostingView = FirstMouseHostingView(rootView: rootView)
        let win = MiniCardWindow(contentView: hostingView)
        win.delegate = self
        win.minSize = NSSize(width: Self.minSide, height: Self.minSide)
        win.maxSize = NSSize(width: 680, height: 820)
        if !win.setFrameUsingName(Self.autosaveName) {
            win.setContentSize(NSSize(width: Self.defaultSide, height: Self.defaultSide))
            win.center()
        }
        win.setFrameAutosaveName(Self.autosaveName)
        applyWindowBehavior(win)
        win.setTrafficLightsVisible(false, animated: false)
        self.window = win
        return win
    }

    private func applyWindowBehavior(_ win: MiniCardWindow) {
        win.level = engine.miniCardPinned ? .floating : .normal
    }

    private func togglePinned() {
        engine.miniCardPinned.toggle()
        if let win = window { applyWindowBehavior(win) }
    }

    private func showMoreMenu() {
        guard let win = window, let contentView = win.contentView else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let hasTrack = engine.hasTrack

        func makeItem(_ title: String, action: Selector, state: NSControl.StateValue = .off, enabled: Bool = true)
            -> NSMenuItem
        {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = state
            item.isEnabled = enabled
            return item
        }

        menu.addItem(
            makeItem(
                L10n.string("miniCard.menu.showTranslation"), action: #selector(toggleTranslationMenu),
                state: engine.miniCardShowTranslation ? .on : .off))
        menu.addItem(
            makeItem(
                L10n.string("miniCard.menu.showOverlay"), action: #selector(toggleOverlayMenu),
                state: engine.overlayEnabled ? .on : .off))
        menu.addItem(.separator())
        menu.addItem(
            makeItem(
                L10n.string("menu.importLyrics"), action: #selector(importLyricsMenu),
                enabled: hasTrack && !engine.editing))
        menu.addItem(
            makeItem(
                L10n.string(engine.pinned ? "menu.unlockAndReload" : "menu.reloadLyrics"),
                action: #selector(reloadLyricsMenu),
                enabled: hasTrack && !engine.editing))
        menu.addItem(.separator())
        menu.addItem(makeItem(L10n.string("menu.settings"), action: #selector(openSettingsMenu)))

        menuOpen = true
        hideTimer?.invalidate()
        hideTimer = nil
        applyChromeVisibility(true, animated: false)
        defer {
            menuOpen = false
            updateChrome(forMouse: NSEvent.mouseLocation, animated: true)
        }
        let mouseInWindow = win.convertPoint(fromScreen: NSEvent.mouseLocation)
        let local = contentView.convert(mouseInWindow, from: nil)
        menu.popUp(positioning: nil, at: NSPoint(x: local.x, y: local.y - 6), in: contentView)
    }

    @objc private func toggleTranslationMenu() { engine.miniCardShowTranslation.toggle() }
    @objc private func toggleOverlayMenu() { engine.overlayEnabled.toggle() }
    @objc private func importLyricsMenu() { engine.importLyrics() }
    @objc private func reloadLyricsMenu() { engine.reloadLyrics() }
    @objc private func openSettingsMenu() { onSettings?() }

    private func toggleLyricsExpansion() {
        guard let win = window else { return }
        let oldFrame = win.frame
        let contentSize = win.contentView?.bounds.size ?? oldFrame.size
        let layout = MiniCardLayout.resolve(for: contentSize)
        let visibleFrame = (win.screen ?? NSScreen.main)?.visibleFrame ?? oldFrame

        let newWidth: CGFloat
        let newHeight: CGFloat
        switch layout {
        case .coverOnly:
            newWidth = oldFrame.width
            newHeight = min(oldFrame.width + max(180, expandedExtraHeight), visibleFrame.height - 40)
        case .verticalSplit(let coverSide):
            expandedExtraHeight = max(180, contentSize.height - coverSide)
            newWidth = oldFrame.width
            newHeight = max(Self.minSide, oldFrame.width)
        case .horizontalSplit(let coverSide):
            newWidth = max(Self.minSide, coverSide)
            newHeight = max(Self.minSide, coverSide)
        }

        // Keep top-left corner anchored while expanding/collapsing downward, clamped to visible screen.
        var originY = oldFrame.maxY - newHeight
        if originY < visibleFrame.minY { originY = visibleFrame.minY }
        let originX = min(max(visibleFrame.minX, oldFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - newWidth))
        let targetFrame = NSRect(x: round(originX), y: round(originY), width: round(newWidth), height: round(newHeight))
        let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        win.setFrame(targetFrame, display: true, animate: animated)
    }

    private func installMonitorsIfNeeded() {
        guard eventMonitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged],
            handler: { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateChrome(forMouse: NSEvent.mouseLocation, animated: true)
                }
            })
        {
            eventMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .mouseEntered, .mouseExited, .leftMouseDragged],
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    self?.updateChrome(forMouse: NSEvent.mouseLocation, animated: true)
                }
                return event
            })
        {
            eventMonitors.append(local)
        }
    }

    private func removeMonitors() {
        for monitor in eventMonitors { NSEvent.removeMonitor(monitor) }
        eventMonitors.removeAll()
    }

    private func updateChrome(forMouse mouse: CGPoint, animated: Bool) {
        guard let win = window, win.isVisible else { return }
        let inWindow = win.frame.contains(mouse)
        let localPoint = CGPoint(x: mouse.x - win.frame.minX, y: mouse.y - win.frame.minY)
        let targetCover = coverRect.isEmpty ? CGRect(origin: .zero, size: win.frame.size) : coverRect
        let inCover = inWindow && targetCover.contains(localPoint)

        if chrome.pointerInCover != inCover {
            chrome.pointerInCover = inCover
        }
        let shouldShow = inCover || controlsLocked || menuOpen

        if shouldShow {
            hideTimer?.invalidate()
            hideTimer = nil
            applyChromeVisibility(true, animated: animated)
        } else if chrome.controlsVisible {
            if !animated {
                applyChromeVisibility(false, animated: false)
            } else if hideTimer == nil {
                hideTimer = scheduleTimer(after: 0.14) { [weak self] in
                    guard let self, !self.chrome.pointerInCover, !self.controlsLocked, !self.menuOpen else { return }
                    self.applyChromeVisibility(false, animated: true)
                }
            }
        }
    }

    private func applyChromeVisibility(_ visible: Bool, animated: Bool) {
        hideTimer?.invalidate()
        hideTimer = nil
        if chrome.controlsVisible != visible {
            chrome.controlsVisible = visible
        }
        window?.setTrafficLightsVisible(visible, animated: animated)
    }
}

private final class MiniCardWindow: NSWindow {
    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 300),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.contentView = contentView
        title = "Lyra"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    func setTrafficLightsVisible(_ visible: Bool, animated: Bool) {
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let alpha: CGFloat = visible ? 1 : 0
        let duration = (!animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) ? 0 : 0.16
        if duration == 0 {
            for type in buttons {
                guard let btn = standardWindowButton(type) else { continue }
                btn.alphaValue = alpha
                btn.isEnabled = visible
            }
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            for type in buttons {
                guard let btn = standardWindowButton(type) else { continue }
                btn.isEnabled = visible
                btn.animator().alphaValue = alpha
            }
        }
    }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
