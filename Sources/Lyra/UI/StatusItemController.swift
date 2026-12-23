import AppKit
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private static let maxStatusWidth: CGFloat = 230

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let updateItem = UpdateService.shared.menuItem()
    private let statusLine = NSMenuItem(title: L10n.string("status.waiting"), action: nil, keyEquivalent: "")
    private let detailLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let offsetLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var settingsWindow: NSWindow?
    private var settingsTabs: PreferencesTabsController?
    private var searchWindow: NSWindow?
    let miniCard: MiniCardController
    private let toggleItem = NSMenuItem(
        title: L10n.string("menu.showLyrics"), action: #selector(toggle), keyEquivalent: "")
    private let miniCardItem = NSMenuItem(
        title: L10n.string("menu.miniCard"), action: #selector(toggleMiniCard), keyEquivalent: "l")
    private let lockItem = NSMenuItem(
        title: L10n.string("menu.lockPosition"), action: #selector(toggleLock), keyEquivalent: "")
    private let earlierItem = NSMenuItem(
        title: L10n.string("menu.earlier"), action: #selector(earlier), keyEquivalent: "")
    private let laterItem = NSMenuItem(title: L10n.string("menu.later"), action: #selector(later), keyEquivalent: "")
    private let resetOffsetItem = NSMenuItem(
        title: L10n.string("menu.resetOffset"), action: #selector(resetOffset), keyEquivalent: "")
    private let searchItem = NSMenuItem(
        title: L10n.string("menu.searchLyrics"), action: #selector(search), keyEquivalent: "")
    private let importItem = NSMenuItem(
        title: L10n.string("menu.importLyrics"), action: #selector(importLyrics), keyEquivalent: "")
    private let reloadItem = NSMenuItem(
        title: L10n.string("menu.reloadLyrics"), action: #selector(reload), keyEquivalent: "")
    private let settingsItem = NSMenuItem(
        title: L10n.string("menu.settings"), action: #selector(settings), keyEquivalent: ",")
    private let quitItem = NSMenuItem(title: L10n.string("menu.quit"), action: #selector(quit), keyEquivalent: "q")
    private unowned let engine: Engine

    init(engine: Engine) {
        self.engine = engine
        self.miniCard = MiniCardController(engine: engine)
        super.init()

        miniCard.onSearch = { [weak self] in self?.openSearch() }
        miniCard.onSettings = { [weak self] in self?.openSettings() }

        menu.autoenablesItems = false
        menu.delegate = self
        statusLine.isEnabled = false
        detailLine.isEnabled = false
        detailLine.isHidden = true
        offsetLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(detailLine)
        menu.addItem(offsetLine)
        menu.addItem(.separator())

        func attach(_ item: NSMenuItem) {
            item.target = self
            menu.addItem(item)
        }
        attach(toggleItem)
        attach(miniCardItem)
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
        attach(settingsItem)
        menu.addItem(updateItem)
        attach(quitItem)

        item.button?.image = StatusBarIcon.makeImage()
        item.menu = menu
        item.isVisible = engine.desktop.style.showMenuBarIcon
    }

    func setMenuBarVisible(_ visible: Bool) { item.isVisible = visible }

    func setStatus(_ primary: String, detail: String? = nil) {
        let truncatedPrimary = Self.truncateMenuText(primary, maxWidth: Self.maxStatusWidth)
        statusLine.title = truncatedPrimary
        statusLine.toolTip = truncatedPrimary == primary ? nil : primary

        let cleanDetail = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        detailLine.isHidden = cleanDetail.isEmpty
        if !cleanDetail.isEmpty {
            let truncatedDetail = Self.truncateMenuText(cleanDetail, maxWidth: Self.maxStatusWidth)
            detailLine.title = truncatedDetail
            detailLine.toolTip = truncatedDetail == cleanDetail ? nil : cleanDetail
        } else {
            detailLine.title = ""
            detailLine.toolTip = nil
        }
    }

    /// Truncates long menu titles to fit within `maxWidth` points so long track titles never stretch `NSMenu`.
    static func truncateMenuText(
        _ text: String,
        maxWidth: CGFloat = maxStatusWidth,
        font: NSFont = .menuFont(ofSize: 0)
    ) -> String {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        func width(_ s: String) -> CGFloat {
            ceil((s as NSString).size(withAttributes: attrs).width)
        }
        guard width(text) > maxWidth else { return text }

        let chars = Array(text)
        let ellipsis = "…"
        var lo = 0
        var hi = chars.count
        var best = ellipsis
        while lo <= hi {
            let mid = (lo + hi) / 2
            let candidate = String(chars.prefix(mid)).trimmingCharacters(in: .whitespacesAndNewlines) + ellipsis
            if width(candidate) <= maxWidth {
                best = candidate
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return best
    }

    func openSettings() { settings() }

    func openSearch() { search() }

    func toggleLockFromBar() { toggleLock() }

    func toggleMiniCardFromMenu() { toggleMiniCard() }

    func applyStyle(_ style: DesktopStyle) { miniCard.applyStyle(style) }

    func bringMiniCardToFrontIfVisible() -> Bool { miniCard.bringToFrontIfVisible() }

    func refreshLocalization() {
        toggleItem.title = L10n.string("menu.showLyrics")
        miniCardItem.title = L10n.string("menu.miniCard")
        lockItem.title = L10n.string("menu.lockPosition")
        earlierItem.title = L10n.string("menu.earlier")
        laterItem.title = L10n.string("menu.later")
        resetOffsetItem.title = L10n.string("menu.resetOffset")
        searchItem.title = L10n.string("menu.searchLyrics")
        importItem.title = L10n.string("menu.importLyrics")
        reloadItem.title = engine.pinned ? L10n.string("menu.unlockAndReload") : L10n.string("menu.reloadLyrics")
        settingsItem.title = L10n.string("menu.settings")
        updateItem.title = UpdateService.shared.title
        quitItem.title = L10n.string("menu.quit")
        offsetLine.title = L10n.format("menu.currentOffset", engine.currentOffset)

        if let tabs = settingsTabs {
            let titles: [(String, String)] = [
                (L10n.string("settings.tab.appearance"), "paintbrush"),
                (L10n.string("settings.tab.general"), "gearshape"),
                (L10n.string("settings.tab.library"), "music.note.list"),
            ]
            for (index, (title, symbol)) in titles.enumerated() where tabs.tabViewItems.indices.contains(index) {
                tabs.tabViewItems[index].label = title
                tabs.tabViewItems[index].image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            }
            if tabs.tabViewItems.indices.contains(tabs.selectedTabViewItemIndex) {
                settingsWindow?.title = tabs.tabViewItems[tabs.selectedTabViewItemIndex].label
            }
        }
        searchWindow?.title = L10n.string("search.windowTitle")
    }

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
        toggleItem.isEnabled = !engine.overlayEnabled || engine.desktop.style.showMenuBarIcon || miniCard.isOpen
        miniCardItem.state = miniCard.isOpen ? .on : .off
        lockItem.state = engine.desktop.style.locked ? .on : .off
        earlierItem.isEnabled = hasTrack
        laterItem.isEnabled = hasTrack
        resetOffsetItem.isEnabled = hasTrack && abs(engine.currentOffset) >= 0.001
        searchItem.isEnabled = hasTrack
        importItem.isEnabled = hasTrack && !engine.editing
        reloadItem.isEnabled = hasTrack && !engine.editing
        reloadItem.title = engine.pinned ? L10n.string("menu.unlockAndReload") : L10n.string("menu.reloadLyrics")
        offsetLine.isHidden = !hasTrack
        offsetLine.title = L10n.format("menu.currentOffset", engine.currentOffset)
    }

    @objc private func toggle() {
        if engine.overlayEnabled && !engine.desktop.style.showMenuBarIcon && !miniCard.isOpen { return }
        engine.overlayEnabled.toggle()
    }
    @objc private func toggleMiniCard() { miniCard.toggle() }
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
        let contentSize = NSSize(width: 780, height: 540)
        let tabs = PreferencesTabsController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []
        tabs.preferredContentSize = contentSize

        let items: [(String, String, AnyView)] = [
            (L10n.string("settings.tab.appearance"), "paintbrush", AnyView(AppearanceSettings(model: engine.desktop))),
            (
                L10n.string("settings.tab.general"), "gearshape",
                AnyView(
                    GeneralSettings(
                        overlay: engine.overlay, miniCard: miniCard,
                        output: engine.output, model: engine.desktop))
            ),
            (
                L10n.string("settings.tab.library"), "music.note.list",
                AnyView(LibrarySettings(engine: engine, model: engine.desktop))
            ),
        ]
        for (title, symbol, rootView) in items {
            let hosting = NSHostingController(rootView: rootView)
            hosting.preferredContentSize = contentSize
            let tab = NSTabViewItem(viewController: hosting)
            tab.label = title
            tab.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(tab)
        }
        settingsTabs = tabs

        let win = NSWindow(contentViewController: tabs)
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.toolbarStyle = .preference
        win.title = L10n.string("settings.tab.appearance")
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
        searchWindow = makeWindow(L10n.string("search.windowTitle"), LyricSearch(engine: engine, track: track))
        NSApp.activate(ignoringOtherApps: true)
        searchWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func importLyrics() { engine.importLyrics() }
    @objc private func reload() { engine.reloadLyrics() }
    @objc private func quit() { NSApp.terminate(nil) }
}
