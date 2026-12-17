import Foundation

// MARK: - Kugou KRC Decoder & Parser

enum KugouKRC {
    private static let xorKey: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69,
    ]
    private static let maxDurationMs: Double = 86_400_000
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
    private static let wordRegex = try! NSRegularExpression(pattern: #"<(-?\d+),(\d+),(\d+)>"#)
    private static let languageRegex = try! NSRegularExpression(pattern: #"^\[language:(.*)\]$"#)

    static func decryptBase64(_ base64: String) -> String? {
        guard
            let raw = Data(
                base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines), options: .ignoreUnknownCharacters
            )
        else { return nil }
        return decryptBytes(raw)
    }

    static func decryptBytes(_ raw: Data) -> String? {
        guard raw.count > 4 else { return nil }
        let body = raw.dropFirst(4)
        var xored = Data(count: body.count)
        for (i, byte) in body.enumerated() {
            xored[i] = byte ^ xorKey[i % xorKey.count]
        }
        guard let inflated = LyricZlib.decompress(xored) else { return nil }
        return String(data: inflated, encoding: .utf8)
    }

    /// Parses decrypted KRC text into word-synced `Line`s and attaches any embedded
    /// `[language:<base64>]` Chinese translation track (type == 1) aligned by line index.
    static func parse(_ text: String) -> [Line] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var languageB64 = ""
        var lines: [Line] = []

        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = String(rawLine).trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            if languageB64.isEmpty,
                let lm = languageRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length))
            {
                languageB64 = ns.substring(with: lm.range(at: 1)).trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let m = lineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                let lineStartMs = Double(ns.substring(with: m.range(at: 1))),
                let lineDurMs = Double(ns.substring(with: m.range(at: 2))),
                lineStartMs.isFinite, lineDurMs.isFinite,
                lineStartMs >= 0, lineDurMs > 0, lineStartMs + lineDurMs <= maxDurationMs
            else { continue }

            let body = ns.substring(with: m.range(at: 3))
            let bodyNS = body as NSString
            let tags = wordRegex.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
            guard !tags.isEmpty else { continue }

            var words: [Word] = []
            for (i, tag) in tags.enumerated() {
                let nextLoc = i + 1 < tags.count ? tags[i + 1].range.location : bodyNS.length
                let token = bodyNS.substring(
                    with: NSRange(location: tag.range.upperBound, length: nextLoc - tag.range.upperBound))
                guard !token.isEmpty,
                    let relStart = Double(bodyNS.substring(with: tag.range(at: 1))),
                    let dur = Double(bodyNS.substring(with: tag.range(at: 2))),
                    relStart.isFinite, dur.isFinite
                else { continue }
                let absStartMs = max(0, lineStartMs + relStart)
                let absEndMs = absStartMs + max(0, dur)
                guard absEndMs <= maxDurationMs else { continue }
                let absStart = absStartMs / 1000
                let absEnd = max(absStart, absEndMs / 1000)
                words.append(Word(start: absStart, end: absEnd, text: token))
            }
            let mergedWords = LyricMerge.mergeWhitespaceTokens(words)
            guard !mergedWords.isEmpty else { continue }
            lines.append(Line(start: lineStartMs / 1000, end: (lineStartMs + lineDurMs) / 1000, words: mergedWords))
        }

        if !languageB64.isEmpty, !lines.isEmpty {
            attachEmbeddedTranslation(base64: languageB64, to: &lines)
        }
        return lines.sorted { $0.start < $1.start }
    }

    private struct LanguagePayload: Decodable {
        struct Track: Decodable {
            let type: Int
            let lyricContent: [[String]]
        }
        let content: [Track]
    }

    private static func attachEmbeddedTranslation(base64: String, to lines: inout [Line]) {
        guard let raw = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
            let payload = try? JSONDecoder().decode(LanguagePayload.self, from: raw),
            let trTrack = payload.content.first(where: { $0.type == 1 }),
            trTrack.lyricContent.count == lines.count
        else { return }

        for i in lines.indices {
            let joined = trTrack.lyricContent[i].joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !LyricRanking.isTranslationNotice(joined),
                TrackMatch.canonical(joined) != TrackMatch.canonical(lines[i].text)
            {
                lines[i].translation = joined
            }
        }
    }
}

// MARK: - QQ Music QRC Decoder & Parser

enum QQQRC {
    private static let maxDurationMs: Double = 86_400_000
    private static let lineHeadRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\]"#)
    private static let wordRegex = try! NSRegularExpression(pattern: #"\((\d+),(\d+)\)"#)
    private static let contentRegex = try! NSRegularExpression(
        pattern: #"LyricContent="(.*)"(?:\s+[A-Za-z_][A-Za-z0-9_:-]*="[^"]*")*\s*/>"#,
        options: [.dotMatchesLineSeparators]
    )

    static func decryptHex(_ hexString: String) -> String? {
        let trimmed = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(trimmed.count / 2)
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex {
            let next = trimmed.index(idx, offsetBy: 2)
            guard let b = UInt8(trimmed[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        guard let decrypted = QQCustom3DES.decrypt(Data(bytes)),
            let inflated = LyricZlib.decompress(decrypted)
        else { return nil }
        return String(data: inflated, encoding: .utf8)
    }

    /// Extracts the first `<Lyric_N ... LyricContent="...">` attribute without a strict XML parser
    /// because QQ does not escape literal double quotes inside lyrics.
    static func extractContent(_ xmlText: String) -> String? {
        guard let startRange = xmlText.range(of: "LyricContent=\"") else { return nil }
        var segment = String(xmlText[startRange.lowerBound...])
        if let nextLyric = segment.range(of: "<Lyric_") {
            segment = String(segment[..<nextLyric.lowerBound])
        }
        let ns = segment as NSString
        guard let m = contentRegex.firstMatch(in: segment, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return LyricEntities.decode(ns.substring(with: m.range(at: 1)))
    }

    static func parse(_ qrcText: String) -> [Line] {
        let normalized = qrcText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines: [Line] = []

        for rawLine in normalized.split(separator: "\n") {
            let line = String(rawLine)
            let ns = line as NSString
            guard let head = lineHeadRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                let lineStartMs = Double(ns.substring(with: head.range(at: 1))),
                let lineDurMs = Double(ns.substring(with: head.range(at: 2))),
                lineStartMs.isFinite, lineDurMs.isFinite,
                lineStartMs >= 0, lineDurMs > 0, lineStartMs + lineDurMs <= maxDurationMs
            else { continue }

            let body = ns.substring(from: head.range.upperBound)
            let bodyNS = body as NSString
            let matches = wordRegex.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
            guard !matches.isEmpty else { continue }

            var words: [Word] = []
            var cursor = 0
            for m in matches {
                let token = bodyNS.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                cursor = m.range.upperBound
                guard !token.isEmpty,
                    let startMs = Double(bodyNS.substring(with: m.range(at: 1))),
                    let durMs = Double(bodyNS.substring(with: m.range(at: 2))),
                    startMs.isFinite, durMs.isFinite
                else { continue }
                let clampedStartMs = max(0, startMs)
                let clampedEndMs = clampedStartMs + max(0, durMs)
                guard clampedEndMs <= maxDurationMs else { continue }
                let s = clampedStartMs / 1000
                let e = max(s, clampedEndMs / 1000)
                words.append(Word(start: s, end: e, text: token))
            }
            let merged = LyricMerge.mergeWhitespaceTokens(words)
            guard !merged.isEmpty else { continue }
            lines.append(Line(start: lineStartMs / 1000, end: (lineStartMs + lineDurMs) / 1000, words: merged))
        }
        return lines.sorted { $0.start < $1.start }
    }
}

// MARK: - Kuwo LRCX Decoder & Parser

enum KuwoLRCX {
    private static let maxDurationMs: Double = 86_400_000
    private static let key = Array("yeelion".utf8)
    private static let headerRegex = try! NSRegularExpression(pattern: #"^\[kuwo:(\d+)"#)
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\[(\d{1,3}):(\d{2})\.(\d{1,3})\](.*)$"#)
    private static let wordRegex = try! NSRegularExpression(pattern: #"<(-?\d+),(-?\d+)(?:,-?\d+)?>"#)

    static func decode(_ raw: Data) -> String? {
        guard raw.count > 14,
            String(decoding: raw.prefix(10), as: UTF8.self).lowercased() == "tp=content",
            let sep = raw.range(of: Data("\r\n\r\n".utf8))
        else { return nil }
        guard let inflated = LyricZlib.decompress(Data(raw[sep.upperBound...])),
            let b64 = String(data: inflated, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            var bytes = Data(base64Encoded: b64, options: .ignoreUnknownCharacters)
        else { return nil }
        for i in bytes.indices {
            bytes[i] ^= key[i % key.count]
        }
        return String(data: bytes, encoding: .utf8)
    }

    static func parse(_ text: String, duration: Double) -> [Line] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var k1 = 0
        var k2 = 0
        for row in normalized.split(separator: "\n") {
            let trimmed = String(row).trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            if let m = headerRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                let v = Int(ns.substring(with: m.range(at: 1)), radix: 8)
            {
                k1 = v / 10
                k2 = v % 10
                break
            }
        }
        guard k1 != 0, k2 != 0 else { return [] }

        var lines: [Line] = []
        for row in normalized.split(separator: "\n") {
            let trimmed = String(row).trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            guard let m = lineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                let mm = Int(ns.substring(with: m.range(at: 1))),
                let ss = Int(ns.substring(with: m.range(at: 2))),
                mm >= 0, ss >= 0, ss < 60
            else { continue }
            let fracStr = ns.substring(with: m.range(at: 3))
            var frac = Int(fracStr) ?? 0
            if fracStr.count == 2 { frac *= 10 } else if fracStr.count == 1 { frac *= 100 }
            let lineStartMs = Double(mm * 60 + ss) * 1000 + Double(frac)
            guard lineStartMs.isFinite, lineStartMs >= 0, lineStartMs <= maxDurationMs else { continue }

            let body = ns.substring(with: m.range(at: 4))
            let bodyNS = body as NSString
            let tags = wordRegex.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
            guard !tags.isEmpty else { continue }

            var words: [Word] = []
            var allZero = true
            let denom1 = Double(2 * k1)
            let denom2 = Double(2 * k2)
            for (i, tag) in tags.enumerated() {
                let a = Double(bodyNS.substring(with: tag.range(at: 1))) ?? 0
                let b = Double(bodyNS.substring(with: tag.range(at: 2))) ?? 0
                guard a.isFinite, b.isFinite else { continue }
                if a != 0 || b != 0 { allZero = false }
                let nextLoc = i + 1 < tags.count ? tags[i + 1].range.location : bodyNS.length
                let token = bodyNS.substring(
                    with: NSRange(location: tag.range.upperBound, length: nextLoc - tag.range.upperBound))
                guard !token.isEmpty else { continue }
                let relStart = floor(abs(a + b) / denom1)
                let relEnd = floor(abs(a - b) / denom2) + relStart
                guard relStart.isFinite, relEnd.isFinite,
                    lineStartMs + relStart <= maxDurationMs,
                    lineStartMs + relEnd <= maxDurationMs
                else { continue }
                let absStart = (lineStartMs + relStart) / 1000
                let absEnd = (lineStartMs + max(relStart, relEnd)) / 1000
                if !words.isEmpty && absStart < words[words.count - 1].end {
                    words[words.count - 1].end = max(words[words.count - 1].start, absStart)
                }
                words.append(Word(start: absStart, end: absEnd, text: token))
            }
            guard !allZero else { continue }
            let merged = LyricMerge.mergeWhitespaceTokens(words)
            guard !merged.isEmpty else { continue }
            let lineStart = lineStartMs / 1000
            let lineEnd = max(lineStart + 0.2, merged.last?.end ?? (lineStart + 3))
            lines.append(Line(start: lineStart, end: lineEnd, words: merged))
        }

        lines.sort { $0.start < $1.start }
        for i in lines.indices {
            let naturalEnd =
                i + 1 < lines.count ? lines[i + 1].start : (duration > lines[i].start ? duration : lines[i].end)
            if lines[i].end <= lines[i].start {
                lines[i].end = max(lines[i].start + 0.2, naturalEnd)
            }
        }
        return lines
    }
}
