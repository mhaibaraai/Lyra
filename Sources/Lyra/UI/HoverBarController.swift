import AppKit

@MainActor
final class HoverBarController: NSObject {
    var onSettings: (() -> Void)?
    var onSearch: (() -> Void)?
    var onToggleLock: (() -> Void)?
    var onMenu: ((NSView) -> Void)?

    let barSize = CGSize(width: 136, height: 32)
    private lazy var panel = HoverBarPanel(size: barSize)
    private let backdrop = NSVisualEffectView()
    private let settingsButton = HoverIconButton()
    private let lockButton = HoverIconButton()
    private let searchButton = HoverIconButton()
    private let moreButton = HoverIconButton()
    private nonisolated(unsafe) var monitors: [Any] = []
    private nonisolated(unsafe) var hideTimer: Timer?
    private var lyricArea = CGRect.zero
    private var screenFrame = CGRect.zero
    private var vertical = false
    private var align = 1
    private var enabled = false
    private var locked = true
    private var hasTrack = false
    private(set) var isBarVisible = false
    private var fadeToken = 0
    private var lightAppearance = false
    var menuOpen = false {
        didSet {
            if !menuOpen && oldValue { checkPointer() }
        }
    }
    var isSuppressed = false {
        didSet {
            if isSuppressed { hideNow(animated: false) }
        }
    }

    var barFrame: CGRect { panel.frame }
    var barContentView: NSView { backdrop }

    override init() {
        super.init()
        buildUI()
    }

    deinit {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        hideTimer?.invalidate()
    }

    func update(
        area: CGRect,
        screenFrame: CGRect,
        vertical: Bool,
        align: Int = 1,
        locked: Bool,
        hasTrack: Bool,
        hideOnCapture: Bool,
        lightAppearance: Bool,
        enabled: Bool,
        pointer: CGPoint? = nil,
        forceReposition: Bool = false
    ) {
        let orientationChanged = self.vertical != vertical || self.align != align || self.screenFrame != screenFrame
        self.lyricArea = area
        self.screenFrame = screenFrame
        self.vertical = vertical
        self.align = align
        self.enabled = enabled
        self.locked = locked
        self.hasTrack = hasTrack
        self.lightAppearance = lightAppearance
        panel.sharingType = hideOnCapture ? .none : .readOnly
        updateAppearance()
        updateButtons(locked: locked, hasTrack: hasTrack)

        guard enabled else {
            stop()
            return
        }
        installMonitorsIfNeeded()
        if isSuppressed {
            hideNow(animated: false)
            return
        }
        let mouse = pointer ?? NSEvent.mouseLocation
        if isBarVisible {
            syncPositionIfNeeded(mouse: mouse, force: orientationChanged || forceReposition)
        }
        evaluatePointer(at: mouse)
    }

    func hideImmediately() {
        hideNow(animated: false)
    }

    func clearButtonHighlights() {
        for button in [settingsButton, searchButton, lockButton, moreButton] {
            button.clearHover()
        }
    }

    func refreshLocalization() {
        applyButtonLabels()
        updateButtons(locked: locked, hasTrack: hasTrack)
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        hideTimer?.invalidate()
        hideTimer = nil
        if !menuOpen { hideNow(animated: false) }
    }

    private func buildUI() {
        backdrop.frame = NSRect(origin: .zero, size: barSize)
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = barSize.height / 2
        backdrop.layer?.masksToBounds = true
        backdrop.layer?.borderWidth = 1

        configureButton(
            settingsButton, symbol: "gearshape", tooltip: L10n.string("hover.settings"), action: #selector(openSettings)
        )
        configureButton(
            searchButton, symbol: "magnifyingglass", tooltip: L10n.string("hover.search"), action: #selector(openSearch)
        )
        configureButton(
            lockButton, symbol: "lock.fill", tooltip: L10n.string("hover.lock"), action: #selector(toggleLock))
        configureButton(
            moreButton, symbol: "ellipsis", tooltip: L10n.string("hover.more"), action: #selector(openMenu(_:)))

        let stack = NSStackView(views: [settingsButton, searchButton, lockButton, moreButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fillEqually
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 6, bottom: 3, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            stack.topAnchor.constraint(equalTo: backdrop.topAnchor),
            stack.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
        ])
        panel.contentView = backdrop
        updateAppearance()
    }

    private func updateAppearance() {
        backdrop.material = lightAppearance ? .popover : .hudWindow
        backdrop.appearance = NSAppearance(named: lightAppearance ? .aqua : .darkAqua)
        backdrop.layer?.borderColor =
            (lightAppearance ? NSColor.black.withAlphaComponent(0.10) : NSColor.white.withAlphaComponent(0.16)).cgColor
        let activeTint =
            lightAppearance ? NSColor.black.withAlphaComponent(0.84) : NSColor.white.withAlphaComponent(0.92)
        let hoverFill =
            lightAppearance ? NSColor.black.withAlphaComponent(0.08) : NSColor.white.withAlphaComponent(0.16)
        for button in [settingsButton, searchButton, lockButton, moreButton] {
            button.hoverFillColor = hoverFill
        }
        settingsButton.contentTintColor = activeTint
        lockButton.contentTintColor = activeTint
        moreButton.contentTintColor = activeTint
    }

    private func configureButton(_ button: HoverIconButton, symbol: String, tooltip: String, action: Selector) {
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.toolTip = tooltip
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    private func applyButtonLabels() {
        let pairs: [(HoverIconButton, String, String)] = [
            (settingsButton, "gearshape", L10n.string("hover.settings")),
            (searchButton, "magnifyingglass", L10n.string("hover.search")),
            (moreButton, "ellipsis", L10n.string("hover.more")),
        ]
        for (button, symbol, tooltip) in pairs {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
            button.toolTip = tooltip
        }
    }

    private func updateButtons(locked: Bool, hasTrack: Bool) {
        lockButton.image = NSImage(
            systemSymbolName: locked ? "lock.fill" : "lock.open",
            accessibilityDescription: L10n.string(locked ? "hover.unlockAccessibility" : "hover.lockAccessibility")
        )
        lockButton.toolTip = L10n.string(locked ? "hover.lockedTooltip" : "hover.unlockedTooltip")
        searchButton.isEnabled = hasTrack
        let activeTint =
            lightAppearance ? NSColor.black.withAlphaComponent(0.84) : NSColor.white.withAlphaComponent(0.92)
        let disabledTint =
            lightAppearance ? NSColor.black.withAlphaComponent(0.28) : NSColor.white.withAlphaComponent(0.35)
        searchButton.contentTintColor = hasTrack ? activeTint : disabledTint
    }

    private func installMonitorsIfNeeded() {
        guard monitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: .mouseMoved, handler: { [weak self] _ in self?.checkPointer() })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: .mouseMoved,
            handler: { [weak self] event in
                self?.checkPointer()
                return event
            })
        {
            monitors.append(local)
        }
    }

    private func checkPointer() {
        evaluatePointer(at: NSEvent.mouseLocation)
    }

    func evaluatePointer(at mouse: CGPoint, immediateHide: Bool = false) {
        guard enabled, !isSuppressed else { return }
        if menuOpen {
            hideTimer?.invalidate()
            hideTimer = nil
            return
        }
        let trigger = lyricArea.insetBy(dx: -16, dy: -16)
        let inside: Bool
        if isBarVisible {
            let barZone = panel.frame.insetBy(dx: -10, dy: -10)
            let bridge: CGRect
            if vertical {
                bridge = CGRect(
                    x: min(lyricArea.minX, panel.frame.minX),
                    y: barZone.minY,
                    width: max(lyricArea.maxX, panel.frame.maxX) - min(lyricArea.minX, panel.frame.minX),
                    height: barZone.height
                )
            } else {
                bridge = CGRect(
                    x: barZone.minX,
                    y: min(lyricArea.minY, panel.frame.minY),
                    width: barZone.width,
                    height: max(lyricArea.maxY, panel.frame.maxY) - min(lyricArea.minY, panel.frame.minY)
                )
            }
            inside = trigger.contains(mouse) || barZone.contains(mouse) || bridge.contains(mouse)
        } else {
            inside = trigger.contains(mouse)
        }
        if inside {
            hideTimer?.invalidate()
            hideTimer = nil
            if !isBarVisible { showBar() }
        } else if isBarVisible {
            if immediateHide {
                hideNow(animated: false)
            } else if hideTimer == nil {
                hideTimer = scheduleTimer(after: 0.18) { [weak self] in
                    guard let self, !self.menuOpen else { return }
                    self.hideNow(animated: true)
                }
            }
        }
    }

    private func computeTargetOrigin() -> CGPoint? {
        guard !screenFrame.isEmpty else { return nil }
        let x: CGFloat
        let y: CGFloat
        if vertical {
            let preferLeft = lyricArea.minX - 10 - barSize.width
            let rawX = preferLeft >= screenFrame.minX ? preferLeft : lyricArea.maxX + 10
            let rawY: CGFloat
            switch align {
            case 0:
                rawY =
                    lyricArea.height >= barSize.height
                    ? lyricArea.maxY - barSize.height : lyricArea.midY - barSize.height / 2
            case 2: rawY = lyricArea.height >= barSize.height ? lyricArea.minY : lyricArea.midY - barSize.height / 2
            default: rawY = lyricArea.midY - barSize.height / 2
            }
            x = min(max(screenFrame.minX, rawX), screenFrame.maxX - barSize.width)
            y = min(max(screenFrame.minY, rawY), screenFrame.maxY - barSize.height)
        } else {
            let rawX: CGFloat
            switch align {
            case 0: rawX = lyricArea.width >= barSize.width ? lyricArea.minX : lyricArea.midX - barSize.width / 2
            case 2:
                rawX =
                    lyricArea.width >= barSize.width
                    ? lyricArea.maxX - barSize.width : lyricArea.midX - barSize.width / 2
            default: rawX = lyricArea.midX - barSize.width / 2
            }
            let preferAbove = lyricArea.maxY + 8
            let rawY =
                preferAbove + barSize.height <= screenFrame.maxY ? preferAbove : lyricArea.minY - 8 - barSize.height
            x = min(max(screenFrame.minX, rawX), screenFrame.maxX - barSize.width)
            y = min(max(screenFrame.minY, rawY), screenFrame.maxY - barSize.height)
        }
        return CGPoint(x: round(x), y: round(y))
    }

    private func syncPositionIfNeeded(mouse: CGPoint, force: Bool) {
        guard let target = computeTargetOrigin() else { return }
        let current = panel.frame.origin
        let drift = hypot(target.x - current.x, target.y - current.y)
        guard force || drift > 1 else { return }
        let pointerOnBar = panel.frame.insetBy(dx: -4, dy: -4).contains(mouse)
        let collides = panel.frame.insetBy(dx: -4, dy: -4).intersects(lyricArea)
        // Hold steady only while the pointer is directly over the buttons, nearby, and clear of the lyrics.
        if !force && pointerOnBar && !collides && drift <= 44 {
            return
        }
        panel.setFrameOrigin(target)
    }

    private func positionPanel() {
        guard let target = computeTargetOrigin() else { return }
        panel.setFrameOrigin(target)
    }

    private func showBar() {
        fadeToken += 1
        isBarVisible = true
        panel.ignoresMouseEvents = false
        positionPanel()
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.14
        if duration == 0 {
            panel.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = 1
        }
    }

    private func hideNow(animated: Bool) {
        hideTimer?.invalidate()
        hideTimer = nil
        fadeToken += 1
        let token = fadeToken
        isBarVisible = false
        panel.ignoresMouseEvents = true
        clearButtonHighlights()
        guard panel.isVisible else { return }
        let duration = (!animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) ? 0 : 0.14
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
                    guard let self, self.fadeToken == token, !self.isBarVisible else { return }
                    self.panel.orderOut(nil)
                }
            })
    }

    @objc private func openSettings() { onSettings?() }
    @objc private func openSearch() { onSearch?() }
    @objc private func toggleLock() { onToggleLock?() }
    @objc private func openMenu(_ sender: NSButton) { onMenu?(sender) }
}
