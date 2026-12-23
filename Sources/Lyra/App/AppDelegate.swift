import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var engine: Engine?
    private var statusController: StatusItemController?
    private nonisolated(unsafe) var languageObserver: NSObjectProtocol?

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let engine = Engine(source: SourceHub(Player.allCases.map { ScriptPlayerSource($0) }))
        let status = StatusItemController(engine: engine)
        engine.onStatus = { [weak status] primary, detail in status?.setStatus(primary, detail: detail) }
        engine.onMenuBarVisibilityChange = { [weak status] visible in status?.setMenuBarVisible(visible) }
        engine.onStyleChange = { [weak status] style in status?.applyStyle(style) }
        engine.overlay.hoverBar.onSettings = { [weak status] in status?.openSettings() }
        engine.overlay.hoverBar.onSearch = { [weak status] in status?.openSearch() }
        engine.overlay.hoverBar.onToggleLock = { [weak status] in status?.toggleLockFromBar() }
        engine.overlay.hoverBar.onMenu = { [weak status] view in status?.showMenu(from: view) }
        self.engine = engine
        self.statusController = status
        installMainMenu(status: status)
        languageObserver = NotificationCenter.default.addObserver(
            forName: .lyraLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshLocalization() }
        }
        UpdateService.shared.start()
        engine.start()
    }

    private func refreshLocalization() {
        guard let status = statusController else { return }
        installMainMenu(status: status)
        status.refreshLocalization()
        engine?.overlay.hoverBar.refreshLocalization()
    }

    /// Accessory apps have no nib-loaded menu bar, so install standard App/File/Edit menus
    /// to enable native keyboard shortcuts (⌘C/⌘V/⌘X/⌘A/⌘Z/⌘W/⌘,/⌘Q) in Settings and Search windows.
    private func installMainMenu(status: StatusItemController) {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Lyra")
        let settingsItem = NSMenuItem(
            title: L10n.string("mainMenu.settings"), action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(UpdateService.shared.menuItem())
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(
                title: L10n.string("mainMenu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        )
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: L10n.string("mainMenu.file"))
        let miniCardMenuItem = NSMenuItem(
            title: L10n.string("mainMenu.miniCard"), action: #selector(toggleMiniCardFromMenu), keyEquivalent: "l")
        miniCardMenuItem.target = self
        fileMenu.addItem(miniCardMenuItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(
            NSMenuItem(
                title: L10n.string("mainMenu.closeWindow"), action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"))
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.string("mainMenu.edit"))
        editMenu.addItem(
            NSMenuItem(title: L10n.string("mainMenu.undo"), action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: L10n.string("mainMenu.redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(
            NSMenuItem(title: L10n.string("mainMenu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(
            NSMenuItem(title: L10n.string("mainMenu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(
            NSMenuItem(title: L10n.string("mainMenu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(
            NSMenuItem(
                title: L10n.string("mainMenu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
        _ = status
    }

    @objc private func openSettingsFromMenu() {
        statusController?.openSettings()
    }

    @objc private func toggleMiniCardFromMenu() {
        statusController?.toggleMiniCardFromMenu()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if statusController?.bringMiniCardToFrontIfVisible() == true { return true }
        statusController?.openSettings()
        return true
    }
}
