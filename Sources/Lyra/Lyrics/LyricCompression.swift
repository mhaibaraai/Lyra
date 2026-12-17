import Foundation
import zlib

// MARK: - Bounded zlib decompression

enum LyricZlib {
    static let defaultMaxBytes = 8 * 1024 * 1024

    static func decompress(_ data: Data, maxBytes: Int = defaultMaxBytes) -> Data? {
        guard !data.isEmpty else { return nil }
        var stream = z_stream()
        guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var output = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        var ok = false

        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)

            while true {
                let status: Int32 = chunk.withUnsafeMutableBytes { outBuf in
                    guard let outBase = outBuf.bindMemory(to: Bytef.self).baseAddress else { return Z_MEM_ERROR }
                    stream.next_out = outBase
                    stream.avail_out = uInt(outBuf.count)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunk.count - Int(stream.avail_out)
                if produced > 0 {
                    if output.count + produced > maxBytes { return }
                    output.append(chunk, count: produced)
                }
                if status == Z_STREAM_END {
                    ok = true
                    return
                }
                if status != Z_OK { return }
            }
        }
        return ok ? output : nil
    }

    static func compress(_ data: Data) -> Data? {
        var stream = z_stream()
        guard deflateInit_(&stream, Z_DEFAULT_COMPRESSION, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { return nil }
        defer { deflateEnd(&stream) }

        var output = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        var ok = false

        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            while true {
                let status: Int32 = chunk.withUnsafeMutableBytes { outBuf in
                    guard let outBase = outBuf.bindMemory(to: Bytef.self).baseAddress else { return Z_MEM_ERROR }
                    stream.next_out = outBase
                    stream.avail_out = uInt(outBuf.count)
                    return deflate(&stream, Z_FINISH)
                }
                let produced = chunk.count - Int(stream.avail_out)
                if produced > 0 { output.append(chunk, count: produced) }
                if status == Z_STREAM_END {
                    ok = true
                    return
                }
                if status != Z_OK { return }
            }
        }
        return ok ? output : nil
    }
}

// MARK: - Entity Decoding & Translation Merging

enum LyricEntities {
    private static let numericEntityRegex = try! NSRegularExpression(pattern: #"&#(\d+);"#)

    static func decode(_ text: String) -> String {
        var s =
            text
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
        let ns = s as NSString
        let matches = numericEntityRegex.matches(in: s, range: NSRange(location: 0, length: ns.length))
        if !matches.isEmpty {
            var mutable = s
            for m in matches.reversed() {
                if let code = UInt32(ns.substring(with: m.range(at: 1))),
                    let scalar = UnicodeScalar(code),
                    let range = Range(m.range, in: mutable)
                {
                    mutable.replaceSubrange(range, with: String(scalar))
                }
            }
            s = mutable
        }
        return s
    }
}

enum LyricMerge {
    static func attachTranslations(_ translations: [Line], to lines: inout [Line], tolerance: Double = 0.45) {
        guard !lines.isEmpty, !translations.isEmpty else { return }
        for translation in translations where !translation.isBlank {
            let text = translation.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !LyricRanking.isTranslationNotice(text) else { continue }
            let before = LyricSchedule.index(of: translation.start, in: lines)
            let candidates = [before, before + 1].filter { lines.indices.contains($0) }
            if let index = candidates.min(by: {
                abs(lines[$0].start - translation.start) < abs(lines[$1].start - translation.start)
            }), abs(lines[index].start - translation.start) <= tolerance {
                if TrackMatch.canonical(text) != TrackMatch.canonical(lines[index].text) {
                    lines[index].translation = text
                }
            }
        }
    }

    /// Folds standalone whitespace tokens into the preceding word so karaoke highlight
    /// does not stall on spaces (common in QQ QRC and Kugou KRC).
    static func mergeWhitespaceTokens(_ words: [Word]) -> [Word] {
        var result: [Word] = []
        for word in words {
            if word.text.trimmingCharacters(in: .whitespaces).isEmpty, !result.isEmpty {
                result[result.count - 1].text += word.text
                result[result.count - 1].end = max(result[result.count - 1].end, word.end)
            } else {
                result.append(word)
            }
        }
        return result
    }

    /// Extracts Kuwo's baked bilingual format where line `i`'s Chinese translation
    /// is placed at the same timestamp as line `i+1`'s foreign original text.
    static func extractKuwoBakedTranslations(from rawRows: [(start: Double, text: String)], duration: Double) -> [Line]
    {
        guard !rawRows.isEmpty else { return [] }
        var groups: [[(start: Double, text: String)]] = []
        for row in rawRows {
            let trimmed = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if let lastStart = groups.last?.first?.start, abs(row.start - lastStart) <= 0.08 {
                groups[groups.count - 1].append((row.start, trimmed))
            } else {
                groups.append([(row.start, trimmed)])
            }
        }

        let pairedBilingual = groups.filter { group in
            group.count == 2
                && LyricRanking.dominantScript(ofText: group[0].text) == .chinese
                && LyricRanking.dominantScript(ofText: group[1].text) != .chinese
        }.count

        var lines: [Line] = []
        if pairedBilingual >= 3 {
            for (idx, group) in groups.enumerated() {
                let nextStart =
                    idx + 1 < groups.count
                    ? groups[idx + 1][0].start : (duration > group[0].start ? duration : group[0].start + 6)
                if group.count == 2,
                    LyricRanking.dominantScript(ofText: group[0].text) == .chinese,
                    LyricRanking.dominantScript(ofText: group[1].text) != .chinese
                {
                    if !lines.isEmpty && lines[lines.count - 1].translation == nil
                        && !LyricRanking.isTranslationNotice(group[0].text)
                    {
                        lines[lines.count - 1].translation = group[0].text
                    }
                    let start = group[1].start
                    let end = max(start + 0.2, nextStart)
                    lines.append(
                        Line(start: start, end: end, words: [Word(start: start, end: end, text: group[1].text)]))
                } else {
                    let start = group[0].start
                    let end = max(start + 0.2, nextStart)
                    if group.count >= 2,
                        LyricRanking.dominantScript(ofText: group[0].text) != .chinese,
                        LyricRanking.dominantScript(ofText: group[1].text) == .chinese
                    {
                        let tr = LyricRanking.isTranslationNotice(group[1].text) ? nil : group[1].text
                        lines.append(
                            Line(
                                start: start, end: end, words: [Word(start: start, end: end, text: group[0].text)],
                                translation: tr))
                    } else if idx == groups.count - 1,
                        LyricRanking.dominantScript(ofText: group[0].text) == .chinese,
                        !lines.isEmpty, lines[lines.count - 1].translation == nil
                    {
                        lines[lines.count - 1].translation = group[0].text
                    } else {
                        lines.append(
                            Line(start: start, end: end, words: [Word(start: start, end: end, text: group[0].text)]))
                    }
                }
            }
            return lines
        }

        for (idx, group) in groups.enumerated() {
            let start = group[0].start
            let end = max(
                start + 0.2,
                idx + 1 < groups.count ? groups[idx + 1][0].start : (duration > start ? duration : start + 6))
            let tr = group.dropFirst().first {
                !LyricRanking.isTranslationNotice($0.text) && $0.text != group[0].text
            }?.text
            lines.append(
                Line(
                    start: start, end: end, words: [Word(start: start, end: end, text: group[0].text)], translation: tr)
            )
        }
        return lines
    }
}
