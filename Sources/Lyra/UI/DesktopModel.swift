import SwiftUI

@MainActor
final class DesktopModel: ObservableObject {
    @Published var style = DesktopStyle.load() {
        didSet {
            if let data = try? JSONEncoder().encode(style) { UserDefaults.standard.set(data, forKey: "desktopStyle") }
            changed?(style)
        }
    }
    @Published var order = LibrarySource.ordered
    @Published var enabled = Set(LibrarySource.ordered.filter(\.enabled))
    @Published var report = LibrarySummary()
    @Published var message: StatusMessage?
    @Published var busy = false
    @Published var confirm = false
    @Published var lightPreview = false
    @Published var showCustomColors = false
    var operation: Task<Void, Never>?
    var changed: ((DesktopStyle) -> Void)?
    var sourcesChanged: (() -> Void)?

    var isDefaultSources: Bool {
        order == LibrarySource.recommendedOrder && enabled == Set(LibrarySource.allCases)
    }

    func applySources() {
        for source in order { source.enabled = enabled.contains(source) }
        UserDefaults.standard.set(order.map(\.rawValue), forKey: "sourceOrder")
        sourcesChanged?()
    }

    func resetSources() {
        LibrarySource.resetDefaults()
        order = LibrarySource.recommendedOrder
        enabled = Set(LibrarySource.allCases)
        sourcesChanged?()
    }
}
