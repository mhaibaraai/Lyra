import Foundation
import Testing

@testable import Lyra

@Test func localizationTablesHaveMatchingKeysAndFormatSpecifiers() throws {
    let tables = ["Localizable", "InfoPlist"]
    for table in tables {
        let en = try loadStringsTable(table, locale: "en")
        let zh = try loadStringsTable(table, locale: "zh-Hans")

        #expect(!en.isEmpty, "en \(table).strings must not be empty")
        #expect(!zh.isEmpty, "zh-Hans \(table).strings must not be empty")

        let enKeys = Set(en.keys)
        let zhKeys = Set(zh.keys)
        #expect(
            enKeys == zhKeys,
            "Key mismatch in \(table).strings: en-only=\(enKeys.subtracting(zhKeys)), zh-only=\(zhKeys.subtracting(enKeys))"
        )

        for key in enKeys.sorted() {
            let enVal = en[key] ?? ""
            let zhVal = zh[key] ?? ""
            #expect(!enVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty en value for \(key)")
            #expect(!zhVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty zh-Hans value for \(key)")
            #expect(
                normalizedSpecifiers(in: enVal) == normalizedSpecifiers(in: zhVal),
                "Format specifier mismatch for key \(key): en=\(enVal) vs zh-Hans=\(zhVal)"
            )
        }
    }
}

@Test func appLanguageResolvesSystemPreferencesAndExplicitOverrides() {
    #expect(AppLanguage.resolveCode(for: .zhHans, preferredLanguages: ["en-US"]) == "zh-Hans")
    #expect(AppLanguage.resolveCode(for: .en, preferredLanguages: ["zh-Hans-CN"]) == "en")

    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: ["zh-Hans-CN", "en-US"]) == "zh-Hans")
    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: ["zh-Hant-TW", "en-US"]) == "zh-Hans")
    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: ["zh-HK", "en-GB"]) == "zh-Hans")
    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: ["en-US", "zh-Hans-CN"]) == "en")
    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: ["ja-JP", "zh-Hans-CN"]) == "zh-Hans")
    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: ["ja-JP", "fr-FR"]) == "en")
    #expect(AppLanguage.resolveCode(for: .system, preferredLanguages: []) == "en")
}

@Test func localizedSourceMapsCanonicalAndCrossSourceStrings() {
    #expect(L10n.localizedSource("网易云音乐", languageCode: "en") == "NetEase")
    #expect(L10n.localizedSource("酷狗音乐", languageCode: "en") == "Kugou")
    #expect(L10n.localizedSource("QQ 音乐", languageCode: "en") == "QQ Music")
    #expect(L10n.localizedSource("酷我音乐", languageCode: "en") == "Kuwo")
    #expect(L10n.localizedSource("本地", languageCode: "en") == "Local")
    #expect(L10n.localizedSource("AMLL", languageCode: "en") == "AMLL")
    #expect(
        L10n.localizedSource(LyricOrigin(primary: "AMLL", translation: "网易云音乐"), languageCode: "en")
            == "AMLL · +NetEase trans.")
    #expect(
        L10n.localizedSource(LyricOrigin(primary: "酷狗音乐", translation: "QQ 音乐"), languageCode: "en")
            == "Kugou · +QQ Music trans.")

    #expect(L10n.localizedSource("网易云音乐", languageCode: "zh-Hans") == "网易云音乐")
    #expect(L10n.localizedSource("本地", languageCode: "zh-Hans") == "本地")
    #expect(
        L10n.localizedSource(LyricOrigin(primary: "AMLL", translation: "网易云音乐"), languageCode: "zh-Hans")
            == "AMLL · 含网易云音乐译文")
}

@Test func desktopStyleAndLibrarySourceLocalizeWithoutBreakingRawValues() {
    #expect(DesktopStyle.Rows.auto.rawValue == "自动")
    #expect(DesktopStyle.Script.simplified.rawValue == "简体")
    #expect(DesktopStyle.Backdrop.darkGlass.rawValue == "深色胶囊")
    #expect(DesktopStyle.TextShadow.soft.rawValue == "柔和")
    #expect(DesktopStyle.HoverAction.controls.rawValue == "显示控制条")
    #expect(LibrarySource.netease.rawValue == "网易云音乐 · music.163.com")

    L10n.withLanguage(.en) {
        #expect(DesktopStyle.Rows.auto.localizedTitle == "Auto")
        #expect(DesktopStyle.Rows.translation.localizedTitle == "Translation")
        #expect(DesktopStyle.Script.simplified.localizedTitle == "Simplified")
        #expect(DesktopStyle.Backdrop.darkGlass.localizedTitle == "Dark Glass")
        #expect(DesktopStyle.Backdrop.none.localizedTitle == "Borderless")
        #expect(DesktopStyle.TextShadow.crisp.localizedTitle == "Crisp")
        #expect(DesktopStyle.HoverAction.controls.localizedTitle == "Control Bar")
        #expect(LyricPalette.all.first?.name == "Frost White")
        #expect(LibrarySource.amll.displayName == "AMLL Community")
        #expect(LibrarySource.netease.displayName == "NetEase Cloud Music")
        #expect(L10n.count("library.trackCount", 1) == "1 track")
        #expect(L10n.count("library.trackCount", 3) == "3 tracks")
        #expect(PlaybackNotice.permissionDenied(.music).localizedMessage.contains("Music"))
    }

    L10n.withLanguage(.zhHans) {
        #expect(DesktopStyle.Rows.auto.localizedTitle == "自动")
        #expect(DesktopStyle.Backdrop.darkGlass.localizedTitle == "深色胶囊")
        #expect(LyricPalette.all.first?.name == "晨霜纯白")
        #expect(LibrarySource.netease.displayName == "网易云音乐")
        #expect(L10n.count("library.trackCount", 1) == "1 首")
        #expect(L10n.count("library.trackCount", 3) == "3 首")
        #expect(PlaybackNotice.permissionDenied(.music).localizedMessage.contains("音乐"))
    }
}

private func loadStringsTable(_ table: String, locale: String) throws -> [String: String] {
    let url = try #require(
        Bundle.module.url(forResource: table, withExtension: "strings", subdirectory: "\(locale).lproj")
            ?? Bundle.module.url(
                forResource: table, withExtension: "strings", subdirectory: "\(locale.lowercased()).lproj")
            ?? Bundle.module.url(forResource: "\(locale).lproj/\(table)", withExtension: "strings"),
        "Missing \(locale).lproj/\(table).strings in Bundle.module"
    )
    let data = try Data(contentsOf: url)
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
    return try #require(plist as? [String: String])
}

/// Extracts format specifiers indexed by argument slot so positional reordering (e.g. `%2$d`, `%1$@`)
/// compares identically across languages.
private func normalizedSpecifiers(in text: String) -> [Int: String] {
    let pattern = #"%([0-9]+\$)?([+\-# 0]*[0-9]*(?:\.[0-9]+)?(?:hh|h|ll|l|q|z|t|j)?[@dDuUxXoOfeEgGcCsSpaAF])"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
    let ns = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
    var result: [Int: String] = [:]
    var nextSlot = 1
    for match in matches {
        let slot: Int
        if match.range(at: 1).location != NSNotFound {
            let rawPos = ns.substring(with: match.range(at: 1)).dropLast()
            slot = Int(rawPos) ?? nextSlot
        } else {
            slot = nextSlot
            nextSlot += 1
        }
        let spec = ns.substring(with: match.range(at: 2))
        result[slot] = spec
    }
    return result
}

@Test func legacyTranslationCacheDecodesIntoSeparateSources() throws {
    let data = Data(#"{"source":"AMLL · 含网易云音乐译文","lines":[],"fetchedAt":0}"#.utf8)
    let lyrics = try JSONDecoder().decode(Lyrics.self, from: data)
    #expect(lyrics.source == "AMLL")
    #expect(lyrics.translationSource == "网易云音乐")
    let saved = try JSONEncoder().encode(lyrics)
    #expect(try JSONDecoder().decode(Lyrics.self, from: saved).origin == lyrics.origin)
}

@Test func resolveBundleMatchesLowercasedSwiftPMLprojAndSkipsEmptyHostLproj() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("lyra-l10n-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: root) }

    // Decoy host bundle with zh-Hans.lproj but no Localizable.strings (e.g. a system test runner).
    let hostBundleURL = root.appendingPathComponent("Host.bundle")
    try fm.createDirectory(
        at: hostBundleURL.appendingPathComponent("zh-Hans.lproj"), withIntermediateDirectories: true)

    // Native SwiftPM resource bundle where zh-Hans.lproj is lowercased to zh-hans.lproj.
    let moduleBundleURL = root.appendingPathComponent("Module.bundle")
    let lowerLproj = moduleBundleURL.appendingPathComponent("zh-hans.lproj")
    try fm.createDirectory(at: lowerLproj, withIntermediateDirectories: true)
    try Data(#""status.waiting" = "等待播放";"#.utf8)
        .write(to: lowerLproj.appendingPathComponent("Localizable.strings"))

    let hostBundle = try #require(Bundle(url: hostBundleURL))
    let moduleBundle = try #require(Bundle(url: moduleBundleURL))

    let lowerOnly = L10n.resolveBundle(for: "zh-Hans", in: [moduleBundle])
    #expect(lowerOnly.localizedString(forKey: "status.waiting", value: nil, table: "Localizable") == "等待播放")

    let resolved = L10n.resolveBundle(for: "zh-Hans", in: [hostBundle, moduleBundle])
    #expect(resolved.localizedString(forKey: "status.waiting", value: nil, table: "Localizable") == "等待播放")

    // Unknown language codes must fall back cleanly without crashing.
    #expect(L10n.string("status.waiting", languageCode: "xx-Unknown") == "status.waiting")
}

@Test func existingMessagesFollowLanguageChanges() {
    let search = StatusMessage.found("Song", 2)
    let library = StatusMessage.matched(1, 0)
    let locked = StatusMessage.locked(LyricOrigin(primary: "AMLL", translation: "网易云音乐"))
    L10n.withLanguage(.en) {
        #expect(search.text == "Found 2 candidates for “Song”")
        #expect(library.text == "Matched 1 track")
        #expect(locked.text.contains("NetEase"))
    }
    L10n.withLanguage(.zhHans) {
        #expect(search.text == "为《Song》找到 2 份候选歌词")
        #expect(library.text == "已匹配 1 首")
        #expect(locked.text.contains("网易云音乐"))
    }
}
