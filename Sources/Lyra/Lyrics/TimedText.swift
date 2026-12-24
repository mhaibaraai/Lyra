import Foundation

final class TimedText: NSObject, XMLParserDelegate {
    static let maxSeconds: Double = 86_400
    static let maxBytes = 2_000_000
    private var parsedEntries: [(key: String?, line: Line)] = []
    private var line: Line?
    private var lineKey: String?
    private var inBody = false
    private var depth = 0
    private var role: String?
    private var language = ""
    private var start: Double?
    private var end: Double?
    private var text = ""

    // Header `<iTunesMetadata><translations>` state
    private var inTranslations = false
    private var inTransliterations = false
    private var inTranslation = false
    private var translationLang = ""
    private var translationKey: String?
    private var translationText = ""
    private var translationBgDepth = 0
    private var currentTrackMap: [String: String] = [:]
    private var translationTracks: [(lang: String, map: [String: String])] = []

    static func parse(_ data: Data) throws -> [Line] {
        try parse(data, fallbackTranslations: [:], preferredLanguage: L10n.currentCode)
    }

    static func parse(
        _ data: Data,
        fallbackTranslations: [String: String],
        preferredLanguage: String = L10n.currentCode
    ) throws -> [Line] {
        guard data.count <= maxBytes, let xml = String(data: data, encoding: .utf8),
            !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY"), !xml.contains("\0")
        else { throw CocoaError(.fileReadCorruptFile) }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        let reader = TimedText()
        parser.delegate = reader
        guard parser.parse(), !reader.parsedEntries.isEmpty else { throw CocoaError(.fileReadCorruptFile) }

        let headerMap = selectTranslationMap(from: reader.translationTracks, preferredLanguage: preferredLanguage)
        let lines: [Line] = reader.parsedEntries.map { entry in
            var line = entry.line
            if line.translation == nil, let key = entry.key {
                let candidate = headerMap[key] ?? fallbackTranslations[key]
                if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                    line.translation = trimmed
                }
            }
            return line
        }
        return lines.sorted { $0.start < $1.start }
    }

    static func extractHeaderTranslations(
        from data: Data,
        preferredLanguage: String = L10n.currentCode
    ) -> [String: String] {
        guard data.count <= maxBytes, let xml = String(data: data, encoding: .utf8),
            !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY"), !xml.contains("\0")
        else { return [:] }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        let reader = TimedText()
        parser.delegate = reader
        guard parser.parse() else { return [:] }
        return selectTranslationMap(from: reader.translationTracks, preferredLanguage: preferredLanguage)
    }

    private static func selectTranslationMap(
        from tracks: [(lang: String, map: [String: String])],
        preferredLanguage: String
    ) -> [String: String] {
        let nonEmpty = tracks.filter { !$0.map.isEmpty }
        guard !nonEmpty.isEmpty else { return [:] }
        let pref = preferredLanguage.lowercased()
        let prefBase = pref.split(separator: "-").first.map(String.init) ?? pref

        func rank(_ rawLang: String) -> Int {
            let lang = rawLang.lowercased()
            if prefBase == "zh" {
                if lang == "zh-hans" || lang == "zh-cn" || lang == "zh-hans-cn" { return 100 }
                if lang.hasPrefix("zh") { return 80 }
                if !pref.isEmpty && (lang == pref || lang.hasPrefix(pref + "-")) { return 70 }
                return 10
            } else {
                if !pref.isEmpty && lang == pref { return 100 }
                if !prefBase.isEmpty && lang.hasPrefix(prefBase) { return 85 }
                if lang.hasPrefix("zh") { return 50 }
                return 10
            }
        }

        return nonEmpty.max(by: { rank($0.lang) < rank($1.lang) })?.map ?? [:]
    }

    private func time(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains(":") {
            let value: Double?
            if trimmed.hasSuffix("ms") {
                value = Double(trimmed.dropLast(2)).map { $0 / 1000 }
            } else if trimmed.hasSuffix("s") {
                value = Double(trimmed.dropLast())
            } else if trimmed.hasSuffix("m") {
                value = Double(trimmed.dropLast()).map { $0 * 60 }
            } else if trimmed.hasSuffix("h") {
                value = Double(trimmed.dropLast()).map { $0 * 3600 }
            } else {
                value = Double(trimmed)
            }
            guard let v = value, v.isFinite, v >= 0, v < Self.maxSeconds else { return nil }
            return v
        }
        let body = trimmed.hasSuffix("s") ? String(trimmed.dropLast()) : trimmed
        let parts = body.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var value = 0.0
        for part in parts {
            guard let n = Double(part), n.isFinite, n >= 0 else { return nil }
            value = value * 60 + n
        }
        return value < Self.maxSeconds ? value : nil
    }

    private func localElementName(_ raw: String) -> String {
        if let colon = raw.lastIndex(of: ":") {
            return String(raw[raw.index(after: colon)...])
        }
        return raw
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
        qualifiedName: String?, attributes attrs: [String: String]
    ) {
        let local = localElementName(name)
        if local == "transliterations" {
            inTransliterations = true
            return
        }
        if local == "translations" && !inTransliterations {
            inTranslations = true
            return
        }
        if inTranslations && !inTransliterations {
            if local == "translation" {
                let kind = attrs["type"]?.lowercased()
                if kind == nil || kind == "subtitle" {
                    inTranslation = true
                    translationLang = attrs["xml:lang"] ?? attrs["lang"] ?? ""
                    currentTrackMap = [:]
                }
            } else if inTranslation && local == "text" {
                translationKey = attrs["for"]
                translationText = ""
                translationBgDepth = 0
            } else if inTranslation && translationKey != nil && local == "span" {
                if translationBgDepth > 0 || attrs["ttm:role"] == "x-bg" {
                    translationBgDepth += 1
                }
            }
            return
        }

        if local == "body" { inBody = true }
        guard inBody else { return }
        if local == "p", let a = time(attrs["begin"]), let b = time(attrs["end"]), a < b {
            line = Line(start: a, end: b, words: [])
            lineKey = attrs["itunes:key"] ?? attrs["key"]
            depth = 0
            text = ""
        } else if local == "span", line != nil {
            depth += 1
            guard depth == 1 else { return }
            flushPlain()
            role = attrs["ttm:role"]
            language = attrs["xml:lang"] ?? ""
            start = attrs["begin"] == nil ? line?.start : time(attrs["begin"])
            end = attrs["end"] == nil ? line?.end : time(attrs["end"])
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTranslation && translationKey != nil {
            if translationBgDepth == 0 {
                translationText += string
            }
            return
        }
        if line != nil && depth <= 1 { text += string }
    }

    private func flushPlain() {
        defer { text = "" }
        guard let a = line?.start, let b = line?.end, !text.isEmpty else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let i = line?.words.indices.last, !text.contains("\n") { line?.words[i].text += " " }
        } else {
            line?.words.append(Word(start: a, end: b, text: text))
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let local = localElementName(name)
        if local == "transliterations" {
            inTransliterations = false
            return
        }
        if inTranslations && !inTransliterations {
            if inTranslation && translationKey != nil && local == "span" {
                if translationBgDepth > 0 { translationBgDepth -= 1 }
            } else if inTranslation && local == "text" {
                if let key = translationKey {
                    let trimmed = translationText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { currentTrackMap[key] = trimmed }
                }
                translationKey = nil
                translationText = ""
                translationBgDepth = 0
            } else if local == "translation" {
                if inTranslation {
                    if !currentTrackMap.isEmpty {
                        translationTracks.append((lang: translationLang, map: currentTrackMap))
                    }
                    inTranslation = false
                    translationLang = ""
                    currentTrackMap = [:]
                }
            } else if local == "translations" {
                inTranslations = false
            }
            return
        }

        if local == "body" { inBody = false }
        guard line != nil else { return }
        if local == "span" {
            depth -= 1
            guard depth == 0 else { return }
            if role == "x-translation", line?.translation == nil || language.hasPrefix("zh") {
                line?.translation = text
            } else if role == nil, let start, let end, start <= end, !text.isEmpty {
                line?.words.append(Word(start: start, end: end, text: text))
            }
            text = ""
        } else if local == "p" {
            flushPlain()
            if let line, !line.isBlank {
                parsedEntries.append((key: lineKey, line: line))
            }
            line = nil
            lineKey = nil
        }
    }
}
