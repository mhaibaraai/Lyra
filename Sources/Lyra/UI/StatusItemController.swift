import AppKit
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let updateItem = UpdateService.shared.menuItem()
    private let statusLine = NSMenuItem(title: "等待播放…", action: nil, keyEquivalent: "")
    private let offsetLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var settingsWindow: NSWindow?
    private var searchWindow: NSWindow?
    private let toggleItem = NSMenuItem(title: "显示歌词", action: #selector(toggle), keyEquivalent: "")
    private let lockItem = NSMenuItem(title: "锁定位置", action: #selector(toggleLock), keyEquivalent: "")
    private let earlierItem = NSMenuItem(title: "歌词提前 0.1 秒", action: #selector(earlier), keyEquivalent: "")
    private let laterItem = NSMenuItem(title: "歌词延后 0.1 秒", action: #selector(later), keyEquivalent: "")
    private let resetOffsetItem = NSMenuItem(title: "重置时间偏移", action: #selector(resetOffset), keyEquivalent: "")
    private let searchItem = NSMenuItem(title: "搜索并选择歌词…", action: #selector(search), keyEquivalent: "")
    private let importItem = NSMenuItem(title: "导入并锁定歌词…", action: #selector(importLyrics), keyEquivalent: "")
    private let reloadItem = NSMenuItem(title: "重新获取歌词", action: #selector(reload), keyEquivalent: "")
    private unowned let engine: Engine

    init(engine: Engine) {
        self.engine = engine
        super.init()

        menu.autoenablesItems = false
        menu.delegate = self
        statusLine.isEnabled = false
        offsetLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(offsetLine)
        menu.addItem(.separator())

        func attach(_ item: NSMenuItem) {
            item.target = self
            menu.addItem(item)
        }
        attach(toggleItem)
        attach(lockItem)
        menu.addItem(.separator())
        attach(earlierItem)
        attach(laterItem)
        attach(resetOffsetItem)
        menu.addItem(.separator())
        attach(searchItem)
        attach(importItem)
        attach(reloadItem)
        menu.addItem(.separator())
        attach(NSMenuItem(title: "设置…", action: #selector(settings), keyEquivalent: ","))
        menu.addItem(updateItem)
        attach(NSMenuItem(title: "退出 Lyra", action: #selector(quit), keyEquivalent: "q"))

        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Lyra")
        item.menu = menu
        item.isVisible = engine.desktop.style.showMenuBarIcon
    }

    func setMenuBarVisible(_ visible: Bool) { item.isVisible = visible }

    func setStatus(_ text: String) { statusLine.title = text }

    func openSettings() { settings() }

    func openSearch() { search() }

    func toggleLockFromBar() { toggleLock() }

    func showMenu(from anchor: NSView) {
        menuWillOpen(menu)
        engine.overlay.hoverBar.clearButtonHighlights()
        engine.overlay.hoverBar.menuOpen = true
        defer {
            engine.overlay.hoverBar.clearButtonHighlights()
            engine.overlay.hoverBar.menuOpen = false
        }
        guard let window = anchor.window else {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 6), in: anchor)
            return
        }
        let anchorScreen = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screenFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? anchorScreen
        let topLeftScreen = Self.menuPopupOrigin(
            menuSize: menu.size, anchorScreen: anchorScreen, screenFrame: screenFrame)
        let local = anchor.convert(window.convertPoint(fromScreen: topLeftScreen), from: nil)
        menu.popUp(positioning: nil, at: local, in: anchor)
    }

    /// Computes the screen-space top-left origin for `NSMenu.popUp` so the entire menu stays visible
    /// regardless of whether the hover bar sits near the top, bottom, left, or right screen edge.
    static func menuPopupOrigin(menuSize: CGSize, anchorScreen: CGRect, screenFrame: CGRect) -> CGPoint {
        let gap: CGFloat = 6
        let pad: CGFloat = 8

        let spaceBelow = anchorScreen.minY - (screenFrame.minY + pad)
        let spaceAbove = (screenFrame.maxY - pad) - anchorScreen.maxY
        let minTop = screenFrame.minY + pad + menuSize.height
        let maxTop = screenFrame.maxY - pad

        let rawTopY: CGFloat
        if spaceBelow >= menuSize.height + gap {
            rawTopY = anchorScreen.minY - gap
        } else if spaceAbove >= menuSize.height + gap {
            rawTopY = anchorScreen.maxY + gap + menuSize.height
        } else {
            rawTopY = spaceAbove >= spaceBelow ? anchorScreen.maxY + gap + menuSize.height : anchorScreen.minY - gap
        }
        let topY = minTop <= maxTop ? min(max(minTop, rawTopY), maxTop) : maxTop

        let spaceRight = (screenFrame.maxX - pad) - anchorScreen.minX
        let spaceLeft = anchorScreen.maxX - (screenFrame.minX + pad)
        let minLeft = screenFrame.minX + pad
        let maxLeft = screenFrame.maxX - pad - menuSize.width

        let rawLeftX: CGFloat
        if spaceRight >= menuSize.width {
            rawLeftX = anchorScreen.minX
        } else if spaceLeft >= menuSize.width {
            rawLeftX = anchorScreen.maxX - menuSize.width
        } else {
            rawLeftX = spaceRight >= spaceLeft ? anchorScreen.minX : anchorScreen.maxX - menuSize.width
        }
        let leftX = minLeft <= maxLeft ? min(max(minLeft, rawLeftX), maxLeft) : minLeft

        return CGPoint(x: round(leftX), y: round(topY))
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateItem.title = UpdateService.shared.title
        updateItem.isEnabled = UpdateService.shared.canCheck
        let hasTrack = engine.hasTrack
        toggleItem.state = engine.overlayEnabled ? .on : .off
        lockItem.state = engine.desktop.style.locked ? .on : .off
        earlierItem.isEnabled = hasTrack
        laterItem.isEnabled = hasTrack
        resetOffsetItem.isEnabled = hasTrack && abs(engine.currentOffset) >= 0.001
        searchItem.isEnabled = hasTrack
        importItem.isEnabled = hasTrack && !engine.editing
        reloadItem.isEnabled = hasTrack && !engine.editing
        reloadItem.title = engine.pinned ? "解除锁定并重新获取" : "重新获取歌词"
        offsetLine.isHidden = !hasTrack
        offsetLine.title = String(format: "当前歌曲偏移：%+.1f 秒", engine.currentOffset)
    }

    @objc private func toggle() { engine.overlayEnabled.toggle() }
    @objc private func earlier() { engine.adjustOffset(by: 0.1) }
    @objc private func later() { engine.adjustOffset(by: -0.1) }
    @objc private func resetOffset() { engine.resetOffset() }
    @objc private func toggleLock() { engine.desktop.style.locked.toggle() }

    private final class PreferencesTabsController: NSTabViewController {
        override var selectedTabViewItemIndex: Int {
            didSet {
                if tabViewItems.indices.contains(selectedTabViewItemIndex) {
                    view.window?.title = tabViewItems[selectedTabViewItemIndex].label
                }
            }
        }
    }

    private func makeSettingsWindow() -> NSWindow {
        let contentSize = NSSize(width: 740, height: 520)
        let tabs = PreferencesTabsController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []
        tabs.preferredContentSize = contentSize

        let items: [(String, String, AnyView)] = [
            ("外观", "paintbrush", AnyView(AppearanceSettings(model: engine.desktop))),
            (
                "通用", "gearshape",
                AnyView(GeneralSettings(overlay: engine.overlay, output: engine.output, model: engine.desktop))
            ),
            ("曲库", "music.note.list", AnyView(LibrarySettings(engine: engine, model: engine.desktop))),
        ]
        for (title, symbol, rootView) in items {
            let hosting = NSHostingController(rootView: rootView)
            hosting.preferredContentSize = contentSize
            let tab = NSTabViewItem(viewController: hosting)
            tab.label = title
            tab.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(tab)
        }

        let win = NSWindow(contentViewController: tabs)
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.toolbarStyle = .preference
        win.title = "外观"
        win.setContentSize(contentSize)
        win.isReleasedWhenClosed = false
        win.center()
        return win
    }

    private func makeWindow<V: View>(_ title: String, _ content: V) -> NSWindow {
        let win = NSWindow(contentViewController: NSHostingController(rootView: content))
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.title = title
        win.isReleasedWhenClosed = false
        win.center()
        return win
    }

    @objc private func settings() {
        if settingsWindow == nil {
            settingsWindow = makeSettingsWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func search() {
        guard let track = engine.track else { return }
        searchWindow?.close()
        searchWindow = makeWindow("选择歌词", LyricSearch(engine: engine, track: track))
        NSApp.activate(ignoringOtherApps: true)
        searchWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func importLyrics() { engine.importLyrics() }
    @objc private func reload() { engine.reloadLyrics() }
    @objc private func quit() { NSApp.terminate(nil) }
}
