import Foundation

/// 仅本地 UserDefaults，没有任何上报。
struct Preferences: Sendable {
    static let appLanguageKey = "appLanguage"
    nonisolated(unsafe) var defaults: UserDefaults = .standard

    var appLanguage: AppLanguage {
        get {
            defaults.string(forKey: Self.appLanguageKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Self.appLanguageKey)
        }
    }

    var overlayEnabled: Bool {
        get { defaults.object(forKey: "overlayEnabled") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "overlayEnabled") }
    }

    var miniCardPinned: Bool {
        get { defaults.object(forKey: "miniCardPinned") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "miniCardPinned") }
    }

    var miniCardShowTranslation: Bool {
        get { defaults.object(forKey: "miniCardShowTranslation") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "miniCardShowTranslation") }
    }

    /// 每首歌单独的时间偏移（秒）。正值 = 歌词提前出现。
    func offset(for key: String) -> TimeInterval {
        (defaults.dictionary(forKey: "offsets") as? [String: Double])?[key] ?? 0
    }

    func setOffset(_ value: TimeInterval, for key: String) {
        var all = (defaults.dictionary(forKey: "offsets") as? [String: Double]) ?? [:]
        if abs(value) < 0.001 { all.removeValue(forKey: key) } else { all[key] = value }
        defaults.set(all, forKey: "offsets")
    }

    func isPinned(for key: String) -> Bool {
        defaults.bool(forKey: "pin." + key)
    }

    func setPinned(_ pinned: Bool, for key: String) {
        if pinned {
            defaults.set(true, forKey: "pin." + key)
        } else {
            defaults.removeObject(forKey: "pin." + key)
        }
    }
}

enum LibrarySource: String, CaseIterable, Sendable {
    case appleMusic = "Apple Music · music.apple.com"
    case amll = "AMLL · raw.githubusercontent.com"
    case kugou = "酷狗音乐 · kugou.com"
    case netease = "网易云音乐 · music.163.com"
    case qq = "QQ 音乐 · c.y.qq.com"
    case kuwo = "酷我音乐 · kuwo.cn"
    case lrclib = "LRCLIB · lrclib.net"
    case vibe = "VIBE · apis.naver.com"
    case petitlyrics = "PetitLyrics · petitlyrics.com"

    var defaultEnabled: Bool {
        self != .appleMusic
    }

    var displayName: String {
        switch self {
        case .appleMusic: return L10n.string("source.appleMusic.name")
        case .amll: return L10n.string("source.amll.name")
        case .kugou: return L10n.string("source.kugou.name")
        case .netease: return L10n.string("source.netease.name")
        case .qq: return L10n.string("source.qq.name")
        case .kuwo: return L10n.string("source.kuwo.name")
        case .lrclib: return L10n.string("source.lrclib.name")
        case .vibe: return L10n.string("source.vibe.name")
        case .petitlyrics: return L10n.string("source.petitlyrics.name")
        }
    }

    var capability: String {
        switch self {
        case .appleMusic: return L10n.string("source.appleMusic.capability")
        case .amll: return L10n.string("source.amll.capability")
        case .kugou: return L10n.string("source.kugou.capability")
        case .netease: return L10n.string("source.netease.capability")
        case .qq: return L10n.string("source.qq.capability")
        case .kuwo: return L10n.string("source.kuwo.capability")
        case .lrclib: return L10n.string("source.lrclib.capability")
        case .vibe: return L10n.string("source.vibe.capability")
        case .petitlyrics: return L10n.string("source.petitlyrics.capability")
        }
    }

    var domain: String {
        switch self {
        case .appleMusic: return "music.apple.com"
        case .amll: return "jsdelivr.net"
        case .kugou: return "kugou.com"
        case .netease: return "music.163.com"
        case .qq: return "y.qq.com"
        case .kuwo: return "kuwo.cn"
        case .lrclib: return "lrclib.net"
        case .vibe: return "apis.naver.com"
        case .petitlyrics: return "petitlyrics.com"
        }
    }

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? defaultEnabled }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }

    var provider: LyricsProvider {
        switch self {
        case .appleMusic: return AppleMusic.shared
        case .amll: return AMLL.shared
        case .kugou: return Kugou()
        case .netease: return NetEase()
        case .qq: return QQMusic()
        case .kuwo: return Kuwo()
        case .lrclib: return LRCLIBProvider()
        case .vibe: return Vibe()
        case .petitlyrics: return PetitLyrics()
        }
    }
}

extension LibrarySource {
    static let recommendedOrder: [LibrarySource] = allCases
    private static let legacyDefaultOrder: [LibrarySource] = [.amll, .netease, .qq, .lrclib]

    static var ordered: [LibrarySource] {
        let keys = UserDefaults.standard.stringArray(forKey: "sourceOrder") ?? []
        let list = keys.compactMap(LibrarySource.init(rawValue:))
        if list.isEmpty || list == legacyDefaultOrder {
            return recommendedOrder
        }
        var merged = list
        if !merged.contains(.appleMusic) {
            merged.insert(.appleMusic, at: 0)
        }
        return merged + allCases.filter { !merged.contains($0) }
    }

    static var isDefaultConfiguration: Bool {
        ordered == recommendedOrder && allCases.allSatisfy { $0.enabled == $0.defaultEnabled }
    }

    static func resetDefaults() {
        for source in allCases { source.enabled = source.defaultEnabled }
        UserDefaults.standard.removeObject(forKey: "sourceOrder")
    }
}

/// Thread-safe, bounded cross-player recording index so identical tracks share cached lyrics
/// and offsets between Apple Music and Spotify without unbounded `UserDefaults` key growth.
final class RecordingIndex: @unchecked Sendable {
    struct Entry: Codable, Sendable {
        var bucket: String
        var album: String
        var seconds: Double
        var key: String
        var updatedAt: Double
    }

    static let shared = RecordingIndex(
        fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lyra/recordings.json")
    )

    private let lock = NSLock()
    private let fileURL: URL?
    private let maxEntries: Int
    private var entries: [Entry]?

    init(fileURL: URL?, maxEntries: Int = 2000) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
    }

    func resolve(_ track: TrackInfo) -> TrackInfo {
        lock.lock()
        defer { lock.unlock() }
        var list = loadEntriesLocked()
        let resolved = Self.resolve(track, in: &list, maxEntries: maxEntries)
        if resolved.didMutate {
            saveEntriesLocked(list)
        }
        return resolved.track
    }

    static func resolve(
        _ track: TrackInfo,
        in entries: inout [Entry],
        maxEntries: Int = 2000
    ) -> (track: TrackInfo, didMutate: Bool) {
        var copy = track
        guard track.duration > 0, !track.artist.isEmpty else {
            copy.sharedKey = track.cacheKey
            return (copy, false)
        }
        let bucket = TrackInfo.normalized(track.artist) + "|" + TrackInfo.normalized(track.title)
        let now = Date().timeIntervalSince1970
        for idx in entries.indices where entries[idx].bucket == bucket {
            let entry = entries[idx]
            guard entry.key.count == 64, entry.key.allSatisfy(\.isHexDigit) else { continue }
            let probe = TrackInfo(title: track.title, artist: track.artist, album: entry.album, duration: entry.seconds)
            if track.sameRecording(as: probe) {
                entries[idx].updatedAt = now
                copy.sharedKey = entry.key
                return (copy, true)
            }
        }
        entries.append(
            Entry(bucket: bucket, album: track.album, seconds: track.duration, key: track.cacheKey, updatedAt: now))
        if entries.count > maxEntries {
            entries.sort { $0.updatedAt > $1.updatedAt }
            entries = Array(entries.prefix(maxEntries))
        }
        copy.sharedKey = track.cacheKey
        return (copy, true)
    }

    private func loadEntriesLocked() -> [Entry] {
        if let entries { return entries }
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([Entry].self, from: data)
        else {
            entries = []
            return []
        }
        entries = decoded
        return decoded
    }

    private func saveEntriesLocked(_ updated: [Entry]) {
        entries = updated
        guard let fileURL else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(updated) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

extension TrackInfo {
    func sameRecording(as other: TrackInfo) -> Bool {
        guard duration > 0, other.duration > 0, abs(duration - other.duration) <= 1,
            !artist.isEmpty, Self.normalized(title) == Self.normalized(other.title),
            Self.normalized(artist) == Self.normalized(other.artist)
        else { return false }
        return !TrackMatch.versionMismatch(
            trackTitle: title, trackAlbum: album, candidateTitle: other.title, candidateAlbum: other.album)
    }

    func resolved() -> TrackInfo {
        RecordingIndex.shared.resolve(self)
    }

    /// Bounded UserDefaults-backed variant kept for isolated unit tests.
    func resolved(in defaults: UserDefaults) -> TrackInfo {
        let storageKey = "recordingIndex.v2"
        var entries =
            (defaults.data(forKey: storageKey).flatMap {
                try? JSONDecoder().decode([RecordingIndex.Entry].self, from: $0)
            })
            ?? []
        let outcome = RecordingIndex.resolve(self, in: &entries)
        if outcome.didMutate, let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
        return outcome.track
    }
}
