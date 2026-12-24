import Combine
import Foundation

enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    var displayName: String {
        switch self {
        case .system: return L10n.string("language.system")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    static func resolveCode(
        for language: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        switch language {
        case .zhHans: return "zh-Hans"
        case .en: return "en"
        case .system:
            for tag in preferredLanguages {
                let lower = tag.lowercased()
                if lower.hasPrefix("zh") { return "zh-Hans" }
                if lower.hasPrefix("en") { return "en" }
            }
            return "en"
        }
    }
}

extension Notification.Name {
    static let lyraLanguageDidChange = Notification.Name("app.lyra.languageDidChange")
}

/// Thread-safe storage for the active language code so non-MainActor callers and unit tests
/// can look up localized strings deterministically without concurrency warnings.
private final class LocalizationStorage: @unchecked Sendable {
    static let shared = LocalizationStorage()

    private let lock = NSLock()
    @TaskLocal static var overrideCode: String?
    private var selectedLanguage: AppLanguage
    private var bundles: [String: Bundle] = [:]

    private init() {
        let raw = UserDefaults.standard.string(forKey: Preferences.appLanguageKey)
        selectedLanguage = raw.flatMap(AppLanguage.init(rawValue:)) ?? .system
    }

    var language: AppLanguage {
        get { lock.withLock { selectedLanguage } }
        set { lock.withLock { selectedLanguage = newValue } }
    }

    var resolvedCode: String {
        Self.overrideCode ?? AppLanguage.resolveCode(for: language)
    }

    func bundle(for code: String) -> Bundle {
        lock.withLock {
            if let cached = bundles[code] { return cached }
            let resolved = Self.loadBundle(for: code)
            bundles[code] = resolved
            return resolved
        }
    }

    /// Prefers `Bundle.main` (standard `Lyra.app/Contents/Resources/{code}.lproj`) before
    /// falling back to SwiftPM's `Lyra_Lyra.bundle` (used by `swift test` and `swift run`).
    /// Never accesses `Bundle.module` directly because SwiftPM's generated accessor calls
    /// `fatalError` in packaged `.app` builds that do not ship `Lyra_Lyra.bundle`.
    /// Native SwiftPM lowercases `.lproj` directories (e.g. `zh-hans.lproj`), while
    /// `Bundle.path(forResource:ofType:)` matches directory names case-sensitively.
    static func loadBundle(for code: String, in candidates: [Bundle]? = nil) -> Bundle {
        if let candidates {
            return resolveBundle(for: code, in: candidates)
        }
        if let main = findLprojBundle(for: code, in: .main) {
            return main
        }
        if let resourceBundle = swiftPMResourceBundle(),
            let spm = findLprojBundle(for: code, in: resourceBundle)
        {
            return spm
        }
        return .main
    }

    private static func resolveBundle(for code: String, in candidates: [Bundle]) -> Bundle {
        for candidate in candidates {
            if let bundle = findLprojBundle(for: code, in: candidate) {
                return bundle
            }
        }
        return .main
    }

    private static func findLprojBundle(for code: String, in candidate: Bundle) -> Bundle? {
        var names = [code]
        let lower = code.lowercased()
        if lower != code { names.append(lower) }
        for loc in candidate.localizations where loc.caseInsensitiveCompare(code) == .orderedSame {
            if !names.contains(loc) { names.append(loc) }
        }
        for name in names {
            if let path = candidate.path(forResource: name, ofType: "lproj"),
                let bundle = Bundle(path: path),
                bundle.url(forResource: "Localizable", withExtension: "strings") != nil
            {
                return bundle
            }
        }
        return nil
    }

    private static func swiftPMResourceBundle() -> Bundle? {
        let bundleName = "Lyra_Lyra.bundle"
        var roots: [URL] = []
        let env = ProcessInfo.processInfo.environment
        if let override = env["PACKAGE_RESOURCE_BUNDLE_PATH"] ?? env["PACKAGE_RESOURCE_BUNDLE_URL"] {
            roots.append(URL(fileURLWithPath: override))
        }
        let classBundle = Bundle(for: LocalizationStorage.self)
        let optionalRoots: [URL?] = [
            Bundle.main.resourceURL,
            classBundle.resourceURL,
            classBundle.bundleURL.deletingLastPathComponent(),
            Bundle.main.bundleURL,
            Bundle.main.executableURL?.deletingLastPathComponent(),
        ]
        roots.append(contentsOf: optionalRoots.compactMap { $0 })
        for root in roots {
            if let bundle = Bundle(url: root.appendingPathComponent(bundleName)) {
                return bundle
            }
        }
        return nil
    }
}

@MainActor
final class Localization: ObservableObject {
    static let shared = Localization()

    let launchCode: String
    @Published var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            persist(language)
            LocalizationStorage.shared.language = language
            NotificationCenter.default.post(name: .lyraLanguageDidChange, object: nil)
        }
    }

    var resolvedCode: String {
        LocalizationStorage.shared.resolvedCode
    }

    var locale: Locale {
        Locale(identifier: resolvedCode)
    }

    var needsRelaunchForSystemUI: Bool {
        AppLanguage.resolveCode(for: language) != launchCode
    }

    private init() {
        let initial = Preferences().appLanguage
        self.language = initial
        LocalizationStorage.shared.language = initial
        self.launchCode = AppLanguage.resolveCode(for: initial)
    }

    private func persist(_ value: AppLanguage) {
        let prefs = Preferences()
        prefs.appLanguage = value
        // Sync AppleLanguages so system panels (NSOpenPanel) and Sparkle match on next launch.
        switch value {
        case .system:
            prefs.defaults.removeObject(forKey: "AppleLanguages")
        case .zhHans:
            prefs.defaults.set(["zh-Hans"], forKey: "AppleLanguages")
        case .en:
            prefs.defaults.set(["en"], forKey: "AppleLanguages")
        }
    }
}

enum L10n {
    static var currentCode: String {
        LocalizationStorage.shared.resolvedCode
    }

    static var currentLocale: Locale {
        Locale(identifier: currentCode)
    }

    static func string(_ key: String) -> String {
        string(key, languageCode: currentCode)
    }

    static func string(_ key: String, languageCode: String) -> String {
        let bundle = LocalizationStorage.shared.bundle(for: languageCode)
        return bundle.localizedString(forKey: key, value: nil, table: "Localizable")
    }

    static func resolveBundle(for code: String, in candidates: [Bundle]) -> Bundle {
        LocalizationStorage.loadBundle(for: code, in: candidates)
    }

    static func format(_ key: String, _ args: CVarArg...) -> String {
        let template = string(key)
        return String(format: template, locale: currentLocale, arguments: args)
    }

    static func count(_ keyPrefix: String, _ value: Int) -> String {
        let key = value == 1 ? "\(keyPrefix).one" : "\(keyPrefix).other"
        return format(key, value)
    }

    static func withLanguage<T>(_ language: AppLanguage, perform body: () throws -> T) rethrows -> T {
        let code: String? =
            switch language {
            case .system: nil
            case .zhHans: "zh-Hans"
            case .en: "en"
            }
        return try LocalizationStorage.$overrideCode.withValue(code, operation: body)
    }

    static func localizedSource(_ origin: LyricOrigin, languageCode: String = currentCode) -> String {
        let primary = localizedSource(origin.primary, languageCode: languageCode)
        guard let donor = origin.translation else { return primary }
        let template = string("source.withTranslation", languageCode: languageCode)
        return String(
            format: template, locale: Locale(identifier: languageCode), primary,
            localizedSource(donor, languageCode: languageCode))
    }

    static func localizedSource(_ raw: String, languageCode: String) -> String {
        switch raw {
        case "酷狗音乐": return string("source.kugou.name", languageCode: languageCode)
        case "网易云音乐": return string("source.netease.short", languageCode: languageCode)
        case "QQ 音乐": return string("source.qq.name", languageCode: languageCode)
        case "酷我音乐": return string("source.kuwo.name", languageCode: languageCode)
        case "本地": return string("source.local.name", languageCode: languageCode)
        default: return raw
        }
    }
}

enum StatusMessage {
    case key(String)
    case found(String, Int)
    case locked(LyricOrigin)
    case matched(Int, Int)

    var text: String {
        switch self {
        case .key(let key): return L10n.string(key)
        case .found(let title, let count):
            let key = count == 1 ? "search.status.found.one" : "search.status.found.other"
            return L10n.format(key, title, count)
        case .locked(let origin):
            return L10n.format("search.status.locked", L10n.localizedSource(origin))
        case .matched(let found, let failed):
            guard failed > 0 else { return L10n.count("library.status.matched", found) }
            let key = found == 1 ? "library.status.matchedWithFailures.one" : "library.status.matchedWithFailures.other"
            return L10n.format(key, found, failed)
        }
    }
}
