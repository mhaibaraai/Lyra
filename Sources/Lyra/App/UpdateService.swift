import Sparkle
import SwiftUI

@MainActor
final class UpdateService: NSObject, ObservableObject, SPUUpdaterDelegate, NSMenuItemValidation {
    static let shared = UpdateService()
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    private var updater: SPUUpdater { controller.updater }
    @Published private(set) var available = false
    @Published private(set) var version: String?
    @Published private(set) var canCheck = false
    @Published private(set) var lastCheck: Date?
    @Published private var automaticallyChecks = false
    @Published private var automaticallyDownloads = false

    var title: String { version.map { "更新至 v\($0)…" } ?? "检查更新…" }

    nonisolated static func versionLabel(_ shortVersion: String?) -> String {
        guard let shortVersion, !shortVersion.isEmpty else { return "Lyra" }
        return "Lyra v\(shortVersion)"
    }

    func start(bundleURL: URL = Bundle.main.bundleURL) {
        guard !available, bundleURL.pathExtension == "app" else { return }
        controller.startUpdater()
        available = true
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticallyChecks)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticallyDownloads)
    }

    var checks: Bool {
        get { automaticallyChecks }
        set {
            guard available else { return }
            automaticallyChecks = newValue
            updater.automaticallyChecksForUpdates = newValue
        }
    }

    var downloads: Bool {
        get { automaticallyDownloads }
        set {
            guard available else { return }
            automaticallyDownloads = newValue
            updater.automaticallyDownloadsUpdates = newValue
        }
    }

    func setAvailableVersion(_ version: String?) {
        self.version = version
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        setAvailableVersion(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) { setAvailableVersion(nil) }

    @objc func check() {
        guard available else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.title = title
        return canCheck
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(check), keyEquivalent: "")
        item.target = self
        return item
    }
}

struct UpdateSettings: View {
    @ObservedObject private var service = UpdateService.shared

    var body: some View {
        Section("软件更新") {
            LabeledContent(
                UpdateService.versionLabel(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            ) {
                Button(service.title) { service.check() }.disabled(!service.canCheck)
            }
            Toggle("自动检查更新", isOn: $service.checks).disabled(!service.available)
            Toggle("自动下载并在退出时安装", isOn: $service.downloads)
                .disabled(!service.available || !service.checks)
            if let date = service.lastCheck {
                LabeledContent("上次检查", value: date.formatted())
            }
        }
    }
}
