import AppKit

enum ScreenCapture {
    @MainActor static var isActive: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.screencaptureui").isEmpty
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var displayKey: String {
        if let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        return localizedName
    }

    /// Returns whether this specific display is currently hosting the active full-screen Space.
    /// On multi-monitor setups, only the active full-screen display is matched so lyrics on another monitor stay visible.
    @MainActor
    var isShowingFullScreenApp: Bool {
        guard NSApp.currentSystemPresentationOptions.contains(.fullScreen) else { return false }
        guard NSScreen.screens.count > 1 else { return true }
        return displayKey == NSScreen.main?.displayKey
    }
}

/// Persists per-screen lyric anchor points normalized to `visibleFrame` so tight-fitting windows
/// stay pinned to the user's chosen alignment edge as lyric length changes, without air-wall clamping.
struct PanelPositions {
    var defaults: UserDefaults = .standard

    private func anchorKey(_ screen: String, _ vertical: Bool) -> String {
        "anchor.\(screen)." + (vertical ? "vertical" : "horizontal")
    }

    private func resetKey(_ screen: String, _ vertical: Bool) -> String {
        "anchor.\(screen)." + (vertical ? "vertical" : "horizontal") + ".reset"
    }

    func save(_ panel: CGRect, in frame: CGRect, screen: String, vertical: Bool, align: Int = 1) {
        let ax = Self.anchorX(for: panel, vertical: vertical, align: align)
        let ay = Self.anchorY(for: panel, vertical: vertical, align: align)
        let nx = (ax - frame.minX) / max(1, frame.width)
        let ny = (ay - frame.minY) / max(1, frame.height)
        defaults.set([nx, ny], forKey: anchorKey(screen, vertical))
        defaults.removeObject(forKey: resetKey(screen, vertical))
    }

    func origin(in frame: CGRect, size: CGSize, screen: String, vertical: Bool, align: Int = 1) -> CGPoint? {
        guard let ratios = defaults.array(forKey: anchorKey(screen, vertical)) as? [Double], ratios.count == 2 else {
            return nil
        }
        let ax = frame.minX + frame.width * ratios[0]
        let ay = frame.minY + frame.height * ratios[1]
        let raw = Self.origin(fromAnchor: CGPoint(x: ax, y: ay), size: size, vertical: vertical, align: align)
        return Self.clamped(origin: raw, size: size, in: frame)
    }

    func reset(screen: String, vertical: Bool) {
        defaults.removeObject(forKey: anchorKey(screen, vertical))
        defaults.removeObject(forKey: resetKey(screen, vertical))
    }

    static func defaultOrigin(in frame: CGRect, size: CGSize, vertical: Bool) -> CGPoint {
        let raw =
            vertical
            ? CGPoint(x: frame.maxX - size.width - 28, y: frame.midY - size.height / 2)
            : CGPoint(x: frame.midX - size.width / 2, y: frame.minY + 56)
        return clamped(origin: raw, size: size, in: frame)
    }

    static func clamped(origin: CGPoint, size: CGSize, in frame: CGRect) -> CGPoint {
        let maxX = max(frame.minX, frame.maxX - size.width)
        let maxY = max(frame.minY, frame.maxY - size.height)
        return CGPoint(
            x: round(min(max(frame.minX, origin.x), maxX)),
            y: round(min(max(frame.minY, origin.y), maxY))
        )
    }

    private static func anchorX(for panel: CGRect, vertical: Bool, align: Int) -> CGFloat {
        guard !vertical else { return panel.midX }
        switch align {
        case 0: return panel.minX
        case 2: return panel.maxX
        default: return panel.midX
        }
    }

    private static func anchorY(for panel: CGRect, vertical: Bool, align: Int) -> CGFloat {
        guard vertical else { return panel.midY }
        switch align {
        case 0: return panel.maxY
        case 2: return panel.minY
        default: return panel.midY
        }
    }

    private static func origin(fromAnchor anchor: CGPoint, size: CGSize, vertical: Bool, align: Int) -> CGPoint {
        let x: CGFloat
        let y: CGFloat
        if vertical {
            x = anchor.x - size.width / 2
            switch align {
            case 0: y = anchor.y - size.height
            case 2: y = anchor.y
            default: y = anchor.y - size.height / 2
            }
        } else {
            switch align {
            case 0: x = anchor.x
            case 2: x = anchor.x - size.width
            default: x = anchor.x - size.width / 2
            }
            y = anchor.y - size.height / 2
        }
        return CGPoint(x: x, y: y)
    }
}

extension DesktopStyle {
    func shouldFade(near: Bool) -> Bool { locked && fadeOnHover && near }
}

@MainActor
final class PointerFade {
    private nonisolated(unsafe) var monitors: [Any] = []
    private var faded = false
    private weak var panel: NSPanel?
    private var area = CGRect.zero
    var isFaded: Bool { faded }

    deinit {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
    }

    func update(panel: NSPanel, area: CGRect, enabled: Bool, pointer: CGPoint? = nil, animated: Bool = true) {
        self.area = area.insetBy(dx: -14, dy: -12)
        self.panel = panel
        guard enabled else {
            stop(restoreAlpha: true)
            return
        }
        if monitors.isEmpty {
            if let global = NSEvent.addGlobalMonitorForEvents(
                matching: .mouseMoved, handler: { [weak self] _ in self?.check() })
            {
                monitors.append(global)
            }
            if let local = NSEvent.addLocalMonitorForEvents(
                matching: .mouseMoved,
                handler: { [weak self] event in
                    self?.check()
                    return event
                })
            {
                monitors.append(local)
            }
        }
        evaluatePointer(at: pointer ?? NSEvent.mouseLocation, animated: animated)
    }

    private func check() {
        evaluatePointer(at: NSEvent.mouseLocation)
    }

    func evaluatePointer(at mouse: CGPoint, animated: Bool = true) {
        let near = area.contains(mouse)
        guard near != faded, let panel else { return }
        faded = near
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = near ? 0 : 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = near ? 0 : 1
        }
    }

    func stop(restoreAlpha: Bool = true) {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        faded = false
        if restoreAlpha { panel?.alphaValue = 1 }
    }
}
