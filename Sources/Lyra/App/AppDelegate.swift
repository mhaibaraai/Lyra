import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var engine: Engine?
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let engine = Engine(source: SourceHub(Player.allCases.map { ScriptPlayerSource($0) }))
        let status = StatusItemController(engine: engine)
        engine.onStatus = { [weak status] text in status?.setStatus(text) }
        engine.onMenuBarVisibilityChange = { [weak status] visible in status?.setMenuBarVisible(visible) }
        engine.overlay.hoverBar.onSettings = { [weak status] in status?.openSettings() }
        engine.overlay.hoverBar.onSearch = { [weak status] in status?.openSearch() }
        engine.overlay.hoverBar.onToggleLock = { [weak status] in status?.toggleLockFromBar() }
        engine.overlay.hoverBar.onMenu = { [weak status] view in status?.showMenu(from: view) }
        self.engine = engine
        self.statusController = status
        installMainMenu(status: status)
        UpdateService.shared.start()
        engine.start()
    }

    /// Accessory apps have no nib-loaded menu bar, so install standard App/File/Edit menus
    /// to enable native keyboard shortcuts (⌘C/⌘V/⌘X/⌘A/⌘Z/⌘W/⌘,/⌘Q) in Settings and Search windows.
    private func installMainMenu(status: StatusItemController) {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Lyra")
        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(UpdateService.shared.menuItem())
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(title: "退出 Lyra", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        fileMenu.addItem(NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
        _ = status
    }

    @objc private func openSettingsFromMenu() {
        statusController?.openSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusController?.openSettings()
        return true
    }
}
