import Foundation

final class TimedText: NSObject, XMLParserDelegate {
    static let maxSeconds: Double = 86_400
    static let maxBytes = 2_000_000
    private var lines: [Line] = []
    private var line: Line?
    private var inBody = false
    private var depth = 0
    private var role: String?
    private var language = ""
    private var start: Double?
    private var end: Double?
    private var text = ""

    static func parse(_ data: Data) throws -> [Line] {
        guard data.count <= maxBytes, let xml = String(data: data, encoding: .utf8),
            !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY"), !xml.contains("\0")
        else { throw CocoaError(.fileReadCorruptFile) }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        let reader = TimedText()
        parser.delegate = reader
        guard parser.parse(), !reader.lines.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return reader.lines.sorted { $0.start < $1.start }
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

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
        qualifiedName: String?, attributes attrs: [String: String]
    ) {
        if name == "body" { inBody = true }
        guard inBody else { return }
        if name == "p", let a = time(attrs["begin"]), let b = time(attrs["end"]), a < b {
            line = Line(start: a, end: b, words: [])
            depth = 0
            text = ""
        } else if name == "span", line != nil {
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
        if name == "body" { inBody = false }
        guard line != nil else { return }
        if name == "span" {
            depth -= 1
            guard depth == 0 else { return }
            if role == "x-translation", line?.translation == nil || language.hasPrefix("zh") {
                line?.translation = text
            } else if role == nil, let start, let end, start <= end, !text.isEmpty {
                line?.words.append(Word(start: start, end: end, text: text))
            }
            text = ""
        } else if name == "p" {
            flushPlain()
            if let line, !line.isBlank { lines.append(line) }
            line = nil
        }
    }
}
