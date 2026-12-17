import Foundation

extension PetitLyrics {
    // MARK: - WSY Word-Synced & Type-2 Binary Decoders

    static func parseWSYBase64(_ b64: String, duration: Double) -> [Line] {
        guard
            let raw = Data(
                base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines), options: .ignoreUnknownCharacters)
        else { return [] }
        return WSYParser.parse(raw, duration: duration)
    }

    /// Decodes PetitLyrics type-2 binary header (`MHDROBJT` + `MLRCOBJT`) to per-line millisecond timestamps.
    static func decodeBinaryLineTimes(_ b64: String) -> [Int]? {
        guard
            let raw = Data(
                base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines), options: .ignoreUnknownCharacters),
            raw.count >= 0xCC,
            String(decoding: raw[0..<8], as: UTF8.self) == "MHDROBJT",
            String(decoding: raw[0x2C..<0x34], as: UTF8.self) == "MLRCOBJT"
        else { return nil }

        let count = Int(readUInt32LE(raw, at: 0x38))
        guard count > 0, count <= 10_000, raw.count >= 0xCC + count * 2 else { return nil }
        let slot = Int(readUInt16LE(raw, at: 0x42))
        if slot > 0, raw.count != 0xCC + count * 2 + slot * count { return nil }

        let swapKey = raw[0x19] != 0
        let rawID = readUInt16LE(raw, at: 0x1A)
        let key: UInt16
        if swapKey {
            key =
                (rawID & 0x0003) | ((rawID & 0x000C) << 2) | ((rawID & 0x0030) >> 2)
                | ((rawID & 0x00C0) << 2) | ((rawID & 0x0300) >> 2) | ((rawID & 0x0C00) << 2)
                | ((rawID & 0x3000) >> 2) | (rawID & 0xC000)
        } else {
            key = rawID
        }

        var result: [Int] = []
        result.reserveCapacity(count)
        var wraps = 0
        var prev = 0
        for i in 0..<count {
            let cs = Int(readUInt16LE(raw, at: 0xCC + 2 * i) ^ key)
            if i > 0, cs < prev { wraps += 1 }
            prev = cs
            result.append((cs + wraps * 65_536) * 10)
        }
        return result
    }

    static func zipLineTimes(_ ms: [Int], text: String, duration: Double) -> [Line] {
        var rows = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while rows.count > ms.count {
            guard rows.last?.trimmingCharacters(in: .whitespaces).isEmpty == true else { return [] }
            rows.removeLast()
        }
        guard rows.count == ms.count else { return [] }
        return ms.enumerated().map { idx, startMs in
            let start = Double(startMs) / 1000
            let nextStart = idx + 1 < ms.count ? Double(ms[idx + 1]) / 1000 : (duration > start ? duration : start + 6)
            let end = max(start + 0.1, nextStart)
            let content = rows[idx].trimmingCharacters(in: .whitespaces)
            return Line(start: start, end: end, words: [Word(start: start, end: end, text: content)])
        }
    }

    static func isSafeXML(_ data: Data) -> Bool {
        guard data.count <= TimedText.maxBytes, let xml = String(data: data, encoding: .utf8) else { return false }
        return !xml.contains("<!DOCTYPE") && !xml.contains("<!ENTITY") && !xml.contains("\0")
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }

    // MARK: - XML Parsers

    final class ResponseParser: NSObject, XMLParserDelegate {
        var status = ""
        var songs: [Song] = []
        private var current: Song?
        private var text = ""

        static func parse(_ data: Data) throws -> (status: String, songs: [Song]) {
            guard isSafeXML(data) else { throw CocoaError(.fileReadCorruptFile) }
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            let delegate = ResponseParser()
            parser.delegate = delegate
            guard parser.parse() else { throw CocoaError(.fileReadCorruptFile) }
            return (delegate.status, delegate.songs)
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            text = ""
            if name == "song" { current = Song() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == "status" {
                status = value
            } else if name == "song", let song = current {
                songs.append(song)
                current = nil
            } else if current != nil {
                switch name {
                case "lyricsId": current?.lyricsID = value
                case "title": current?.title = value
                case "artist": current?.artist = value
                case "album": current?.album = value
                case "duration":
                    if let d = Double(value), d >= 0, d <= 86_400_000 { current?.durationMs = Int(d) }
                case "lyricsType": current?.lyricsType = value
                case "isOfficial": current?.isOfficial = (value == "1")
                case "lyricsData": current?.lyricsData = value
                default: break
                }
            }
            text = ""
        }
    }

    final class WSYParser: NSObject, XMLParserDelegate {
        private struct RawWord {
            var startMs: Int
            var endMs: Int
            var text: String
        }
        private var lines: [[RawWord]] = []
        private var currentLine: [RawWord]?
        private var currentWord: (start: Int?, end: Int?, text: String)?
        private var text = ""

        static func parse(_ data: Data, duration: Double) -> [Line] {
            guard isSafeXML(data) else { return [] }
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            let delegate = WSYParser()
            parser.delegate = delegate
            guard parser.parse() else { return [] }

            var built: [Line] = []
            var lastStart = -1.0
            for rawWords in delegate.lines {
                let merged = mergeLatinAndSpaces(rawWords)
                guard let first = merged.first else { continue }
                let start = Double(first.startMs) / 1000
                guard start >= lastStart else { continue }
                lastStart = start
                let words = merged.map {
                    Word(start: Double($0.startMs) / 1000, end: Double($0.endMs) / 1000, text: $0.text)
                }
                let end = max(start + 0.1, words.last?.end ?? (start + 3))
                built.append(Line(start: start, end: end, words: words))
            }
            for i in built.indices {
                let cap =
                    i + 1 < built.count ? built[i + 1].start : (duration > built[i].start ? duration : built[i].end)
                if built[i].end <= built[i].start { built[i].end = max(built[i].start + 0.1, cap) }
            }
            return built
        }

        /// PetitLyrics emits English words one letter per `<word>`; merge contiguous Latin letters into words.
        private static func mergeLatinAndSpaces(_ raw: [RawWord]) -> [RawWord] {
            var out: [RawWord] = []
            for w in raw {
                if let last = out.last,
                    (isLatinToken(last.text) && isLatinToken(w.text))
                        || w.text.trimmingCharacters(in: .whitespaces).isEmpty
                {
                    out[out.count - 1].text += w.text
                    out[out.count - 1].endMs = max(out[out.count - 1].endMs, w.endMs)
                } else {
                    out.append(w)
                }
            }
            return out
        }

        private static func isLatinToken(_ s: String) -> Bool {
            !s.isEmpty
                && s.unicodeScalars.allSatisfy { sc in
                    (sc.value < 128 && (CharacterSet.alphanumerics.contains(sc) || sc == "'")) || sc == "’"
                }
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            text = ""
            if name == "line" {
                currentLine = []
            } else if name == "word", currentLine != nil {
                currentWord = (nil, nil, "")
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "word", let w = currentWord {
                if let s = w.start, s >= 0, s <= 86_400_000, !w.text.isEmpty {
                    let e = min(86_400_000, max(s, w.end ?? s))
                    var list = currentLine ?? []
                    if !list.isEmpty && s < list[list.count - 1].endMs {
                        list[list.count - 1].endMs = max(list[list.count - 1].startMs, s)
                    }
                    list.append(RawWord(startMs: s, endMs: e, text: w.text))
                    currentLine = list
                }
                currentWord = nil
            } else if name == "line", let l = currentLine {
                if !l.isEmpty { lines.append(l) }
                currentLine = nil
            } else if currentWord != nil {
                switch name {
                case "starttime": currentWord?.start = Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
                case "endtime": currentWord?.end = Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
                case "wordstring": currentWord?.text = text
                default: break
                }
            }
            text = ""
        }
    }
}
