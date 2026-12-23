import AppKit
import Foundation
import Testing

@testable import Lyra

@Test @MainActor func updateServiceStaysUnavailableOutsideAppBundle() {
    let service = UpdateService()
    service.start(bundleURL: URL(fileURLWithPath: "/tmp/Lyra"))

    #expect(!service.available)
    #expect(!service.canCheck)
    #expect(!service.checks)
    #expect(!service.downloads)

    service.checks = true
    service.downloads = true
    service.check()

    #expect(!service.checks)
    #expect(!service.downloads)
}

@Test @MainActor func updateServiceTracksVersionAndValidatesMenuItem() {
    L10n.withLanguage(.zhHans) {
        let service = UpdateService()
        let item = service.menuItem()

        #expect(service.title == "检查更新…")
        #expect(item.title == "检查更新…")
        #expect(item.target === service)
        #expect(!service.validateMenuItem(item))

        service.setAvailableVersion("0.2.0")
        #expect(service.title == "更新至 v0.2.0…")
        #expect(!service.validateMenuItem(item))
        #expect(item.title == "更新至 v0.2.0…")

        service.setAvailableVersion(nil)
        #expect(service.title == "检查更新…")
        #expect(!service.validateMenuItem(item))
        #expect(item.title == "检查更新…")
    }

    L10n.withLanguage(.en) {
        let service = UpdateService()
        let item = service.menuItem()

        #expect(service.title == "Check for Updates…")
        #expect(item.title == "Check for Updates…")

        service.setAvailableVersion("0.2.0")
        #expect(service.title == "Update to v0.2.0…")
        #expect(!service.validateMenuItem(item))
        #expect(item.title == "Update to v0.2.0…")
    }
}

@Test func updateServiceFormatsVersionLabel() {
    #expect(UpdateService.versionLabel("0.1.0") == "Lyra v0.1.0")
    #expect(UpdateService.versionLabel("") == "Lyra")
    #expect(UpdateService.versionLabel(nil) == "Lyra")
}
